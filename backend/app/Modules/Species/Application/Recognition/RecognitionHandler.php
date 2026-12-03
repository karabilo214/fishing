<?php

declare(strict_types=1);

namespace App\Modules\Species\Application\Recognition;

use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiGeneration;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\Media\PrivateAiPhotos;
use App\Shared\Contracts\Operations\ConfidentialOperation;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\QuotaResultAccounting;
use App\Shared\Contracts\Quota\QuotaCharge;
use Illuminate\Contracts\Config\Repository;
use Illuminate\Contracts\Encryption\Encrypter;
use Illuminate\Database\ConnectionInterface;
use SensitiveParameter;

final readonly class RecognitionHandler implements QuotaResultAccounting, ConfidentialOperation
{
    public const string TYPE = 'ai.fish_recognition';
    public function __construct(private AiGeneration $generation, private AiTaskRegistry $registry, private AiAnswerValidation $validation, private PrivateAiPhotos $photos, private \App\Shared\Contracts\Species\SpeciesCatalogue $catalogue, private Repository $config, private ConnectionInterface $db, private Encrypter $encryption) {}
    public function type(): string
    {
        return self::TYPE;
    }
    public function queue(): string
    {
        return 'ai';
    }
    public function quotaCharge(OperationContext $context): QuotaCharge
    {
        return new QuotaCharge(self::TYPE, 1);
    }
    public function handle(OperationContext $context): array
    {
        if ($this->config->get('fish_recognition.enabled') !== true) {
            throw new AiUnavailable();
        }
        $this->requireSource($context);
        $input = $this->input($context);
        $generated = $this->generation->generate(AiTaskType::FishRecognition, $context, $input);
        $this->db->table('fish_recognition_inputs')->where('operation_id', $context->operationId)->where('user_id', $context->userId)->update(['generated' => true]);
        return ['task_version' => $generated->taskVersion, 'answer' => $generated->answer->json()];
    }
    public function validateResult(OperationContext $context, #[SensitiveParameter] array $result): array
    {
        $this->requireSource($context);
        $version = $result['task_version'] ?? null;
        $answer = $result['answer'] ?? null;
        if (! is_string($version) || ! is_string($answer)) {
            throw new AiUnavailable();
        }
        $checked = $this->validation->validate($this->registry->resolve(AiTaskType::FishRecognition, $version), $context, $this->input($context), $answer);
        $recognition = json_decode($checked->json(), true, flags: JSON_THROW_ON_ERROR);
        if (!is_array($recognition)) {
            throw new AiUnavailable();
        }
        /** @var array<string,mixed> $recognition Validated output is a JSON object. */
        return ['recognition' => $recognition, 'task_version' => $version, 'checked_at' => $checked->checkedAt, 'warnings' => $checked->warnings,
            'resolved_species' => $this->resolveSpecies($context, $recognition),'legality' => ['status' => 'unknown','reason' => 'rules_unavailable'],
            'quota_units' => 1, 'media_id' => $context->payload['media_id'], 'source_sha256' => $context->payload['source_sha256']];
    }
    public function consumesQuota(OperationContext $context, #[SensitiveParameter] array $result): bool
    {
        return ($result['quota_units'] ?? null) === 1;
    }
    public function deliver(OperationContext $context, #[SensitiveParameter] array $result): array
    {
        if (! is_array($result['recognition'] ?? null)) {
            throw new AiUnavailable();
        }
        return $this->validateResult($context, ['task_version' => $result['task_version'] ?? null, 'answer' => json_encode($result['recognition'], JSON_THROW_ON_ERROR)]);
    }
    /**
     * @param array<string,mixed> $answer
     * @return array<string,mixed>
     */
    private function resolveSpecies(OperationContext $context, #[SensitiveParameter] array $answer): array
    {
        $version = $context->payload['catalogue_version'] ?? null;
        if (!is_string($version)) {
            throw new AiUnavailable();
        }
        $resolve = function (mixed $candidate) use ($version): ?array {
            if ($candidate === null) {
                return null;
            }
            if (!is_array($candidate) || !is_string($candidate['scientific_name'] ?? null)) {
                throw new AiUnavailable();
            }
            $name = $candidate['scientific_name'];
            $taxon = $this->catalogue->findScientificName($name, $version);
            return ['scientific_name' => $name,'species_id' => $taxon?->id,'match_status' => $taxon === null ? 'unmatched' : 'exact'];
        };
        $alternatives = $answer['alternatives'] ?? null;
        if (!is_array($alternatives)) {
            throw new AiUnavailable();
        }
        return ['catalogue_version' => $version,'identification' => $resolve($answer['identification'] ?? null),'alternatives' => array_map($resolve, $alternatives)];
    }
    private function input(OperationContext $context): string
    {
        $cipher = $this->db->table('fish_recognition_inputs')->where('operation_id', $context->operationId)->where('user_id', $context->userId)->value('input_ciphertext');
        if (! is_string($cipher)) {
            throw new AiUnavailable();
        }
        $input = $this->encryption->decrypt($cipher, false);
        if (!is_string($input)) {
            throw new AiUnavailable();
        }
        $referenceHash = $context->payload['reference_hash'] ?? null;
        if (!is_string($referenceHash)) {
            throw new AiUnavailable();
        }
        $decoded = json_decode($input, true, flags: JSON_THROW_ON_ERROR);
        if (!is_array($decoded) || !array_key_exists('reference', $decoded) || !hash_equals($referenceHash, hash('sha256', json_encode($decoded['reference'], JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION)))) {
            throw new AiUnavailable();
        }
        return $input;
    }
    private function requireSource(OperationContext $context): void
    {
        $version = $context->payload['catalogue_version'] ?? null;
        if (!is_string($version)) {
            throw new AiUnavailable();
        }
        $this->catalogue->findScientificName('', $version);
        $media = $context->payload['media_id'] ?? null;
        $sha = $context->payload['source_sha256'] ?? null;
        if (! is_string($media) || ! is_string($sha)) {
            throw new AiUnavailable();
        }
        $projection = $this->photos->project($context->userId, $media, $sha);
        if ($projection->sha256 !== ($context->payload['projection_sha256'] ?? null) || $projection->revision !== ($context->payload['projection_revision'] ?? null)) {
            throw new AiUnavailable();
        }
    }
}
