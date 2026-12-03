<?php

declare(strict_types=1);

namespace App\Modules\Species\Application\Recognition;

use App\Modules\Auth\Contracts\Accounts;
use App\Shared\Contracts\Ai\AiTaskPlan;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\Media\PrivateAiPhotos;
use App\Shared\Contracts\Operations\Operations;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use App\Shared\Infrastructure\Operations\Operation;
use Illuminate\Contracts\Config\Repository;
use Illuminate\Contracts\Encryption\Encrypter;
use Illuminate\Database\ConnectionInterface;
use SensitiveParameter;

final readonly class RecognitionRequests
{
    public function __construct(private Operations $operations, private PrivateAiPhotos $photos, private \App\Shared\Contracts\Species\SpeciesCatalogue $catalogue, private AiTaskPlan $plan, private Repository $config, private Accounts $accounts, private ConnectionInterface $db, private Encrypter $encryption) {}
    /** @param array{description:string,length_m:float}|null $reference */
    public function start(string $owner, string $media, string $language, string $key, #[SensitiveParameter] ?array $reference = null): Operation
    {
        $referenceHash = hash('sha256', json_encode($reference, JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION));
        if ($key === '') {
            throw ApiException::of(ErrorCode::IdempotencyKeyRequired);
        }
        if (preg_match('/^[A-Za-z0-9._:-]{8,255}$/D', $key) !== 1) {
            throw ApiException::of(ErrorCode::IdempotencyKeyInvalid);
        }
        $account = $this->accounts->summary($owner);
        if (! $account->emailVerified || $account->blockedAt !== null || $account->deletionScheduledFor !== null) {
            throw ApiException::of(ErrorCode::Forbidden);
        }
        if ($existing = $this->operations->findRequest($owner, RecognitionHandler::TYPE, $key)) {
            if (($existing->payload['media_id'] ?? null) !== $media || ($existing->payload['language'] ?? null) !== $language || ($existing->payload['reference_hash'] ?? null) !== $referenceHash) {
                throw ApiException::of(ErrorCode::IdempotencyKeyReused);
            }
            return $this->operations->start($owner, RecognitionHandler::TYPE, $existing->payload, $key);
        }
        if ($this->config->get('fish_recognition.enabled') !== true) {
            throw new AiUnavailable();
        }
        foreach ($this->plan->configurations(AiTaskType::FishRecognition) as $configuration) {
            if (! $configuration->acceptsImages || $configuration->inputContractVersion !== 'ai-fish-recognition-input/v1' || $configuration->outputContractVersion !== 'ai-fish-recognition-output/v1') {
                throw new AiUnavailable();
            }
        }
        $catalogueVersion = $this->catalogue->currentVersion();
        $projection = $this->photos->project($owner, $media);
        $payload = ['media_id' => $media, 'language' => $language, 'source_sha256' => $projection->sourceSha256, 'projection_sha256' => $projection->sha256, 'projection_revision' => $projection->revision,'catalogue_version' => $catalogueVersion,'reference_hash' => $referenceHash];
        $input = json_encode(['schema_version' => 'ai-fish-recognition-input/v1', 'task_type' => 'FISH_RECOGNITION', 'language' => $language,'reference' => $reference,
            'facts' => ['schema' => 'ai-facts/v1', 'collected_at' => now('UTC')->format(DATE_ATOM), 'sections' => (object) [], 'gaps' => []],
            'relevant_history' => [], 'tackle' => [], 'constraints' => [], 'photos' => [['id' => $media, 'media_type' => $projection->mime, 'sha256' => $projection->sourceSha256]]], JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION);
        try {
            return $this->db->transaction(function () use ($owner, $key, $payload, $input): Operation {
                $operation = $this->operations->start($owner, RecognitionHandler::TYPE, $payload, $key);
                if (! $this->db->table('fish_recognition_inputs')->where('operation_id', $operation->id)->exists()) {
                    $this->db->table('fish_recognition_inputs')->insert(['operation_id' => $operation->id, 'user_id' => $owner, 'input_ciphertext' => $this->encryption->encrypt($input, false), 'generated' => false, 'created_at' => now()]);
                }
                return $operation;
            });
        } catch (\Illuminate\Database\QueryException) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
    }
}
