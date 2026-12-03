<?php

declare(strict_types=1);

namespace App\Modules\PhotoAnalysis\Application;

use App\Modules\Auth\Contracts\Accounts;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\AiTaskPlan;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\Media\PrivateAiPhotos;
use App\Shared\Contracts\Operations\Operations;
use App\Shared\Contracts\Recommendation\FactSection;
use App\Shared\Contracts\Recommendation\RecommendationWaterbodies;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use App\Shared\Infrastructure\Operations\Operation;
use DateTimeImmutable;
use Illuminate\Contracts\Config\Repository;
use Illuminate\Contracts\Encryption\Encrypter;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Database\QueryException;

final readonly class PhotoAnalysisRequests
{
    public function __construct(
        private Operations $operations,
        private PrivateAiPhotos $photos,
        private AiTaskPlan $plan,
        private Repository $config,
        private Accounts $accounts,
        private ConnectionInterface $db,
        private Encrypter $encryption,
        private RecommendationWaterbodies $waterbodies,
    ) {}

    public function start(string $owner, string $media, string $language, string $key, ?string $waterbodyId = null): Operation
    {
        $media = strtolower($media);
        $waterbodyId = $waterbodyId === null ? null : strtolower($waterbodyId);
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
        if ($existing = $this->operations->findRequest($owner, PhotoAnalysisHandler::TYPE, $key)) {
            if (($existing->payload['media_id'] ?? null) !== $media
                || ($existing->payload['language'] ?? null) !== $language
                || ($existing->payload['waterbody_id'] ?? null) !== $waterbodyId) {
                throw ApiException::of(ErrorCode::IdempotencyKeyReused);
            }

            return $this->operations->start($owner, PhotoAnalysisHandler::TYPE, $existing->payload, $key);
        }
        if ($this->config->get('photo_analysis.enabled') !== true) {
            throw new AiUnavailable();
        }
        $this->assertConfigurations($this->plan->configurations(AiTaskType::PhotoAnalysis));
        $projection = $this->photos->project($owner, $media);
        $payload = [
            'waterbody_id' => $waterbodyId,
            'media_id' => $media,
            'language' => $language,
            'source_sha256' => $projection->sourceSha256,
            'projection_sha256' => $projection->sha256,
            'projection_revision' => $projection->revision,
        ];
        $at = now('UTC')->toDateTimeImmutable();
        $input = json_encode([
            'schema_version' => PhotoAnalysisHandler::INPUT_CONTRACT,
            'task_type' => AiTaskType::PhotoAnalysis->value,
            'grid' => PhotoAnalysisHandler::GRID,
            'language' => $language,
            'facts' => $this->facts($waterbodyId, $at),
            'relevant_history' => [],
            'tackle' => [],
            'constraints' => [],
            'photos' => [['id' => $media, 'media_type' => $projection->mime, 'sha256' => $projection->sourceSha256]],
        ], JSON_THROW_ON_ERROR);

        try {
            return $this->db->transaction(function () use ($owner, $key, $payload, $input): Operation {
                // The operation's transaction lock serializes an identical intent and its encrypted snapshot.
                $operation = $this->operations->start($owner, PhotoAnalysisHandler::TYPE, $payload, $key);
                if (! $this->db->table('photo_analysis_inputs')->where('operation_id', $operation->id)->exists()) {
                    $this->db->table('photo_analysis_inputs')->insert([
                        'operation_id' => $operation->id,
                        'user_id' => $owner,
                        'input_ciphertext' => $this->encryption->encrypt($input, false),
                        'generated' => false,
                        'created_at' => now('UTC'),
                    ]);
                }

                return $operation;
            });
        } catch (QueryException) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
    }

    /** @param iterable<AiTaskConfiguration> $configurations */
    private function assertConfigurations(iterable $configurations): void
    {
        $configured = false;
        foreach ($configurations as $configuration) {
            if (! $configuration->acceptsImages
                || $configuration->inputContractVersion !== PhotoAnalysisHandler::INPUT_CONTRACT
                || $configuration->outputContractVersion !== PhotoAnalysisHandler::OUTPUT_CONTRACT) {
                throw new AiUnavailable();
            }
            $configured = true;
        }
        if (! $configured) {
            throw new AiUnavailable();
        }
    }

    /** @return array<string, mixed> */
    private function facts(?string $waterbodyId, DateTimeImmutable $at): array
    {
        $body = $waterbodyId === null ? null : $this->waterbodies->find($waterbodyId);
        if ($waterbodyId !== null && $body === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        $sections = [];
        $gaps = [];
        foreach (['waterbody', 'depths'] as $name) {
            $section = ($body?->sections[$name] ?? FactSection::missing($waterbodyId === null ? 'waterbody_not_selected' : 'section_unavailable'))->toArray($at);
            $sections[$name] = $section;
            if ($section['status'] !== 'available' || $section['stale']) {
                $gaps[] = $name;
            }
        }

        return [
            'schema' => 'ai-facts/v1',
            'collected_at' => $at->format(DATE_ATOM),
            'waterbody_id' => $waterbodyId,
            'sections' => $sections,
            'gaps' => $gaps,
        ];
    }
}
