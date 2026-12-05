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

/**
 * @phpstan-type CastingCandidate array{distance_min_m:int|float,distance_max_m:int|float,depth_min_m:int|float,depth_max_m:int|float|null,quality:int,partial_depth_coverage?:bool,polygon:list<list<int|float>>}
 * @phpstan-type CastingInput array{method:string,target_species?:string|null,candidates:list<CastingCandidate>}
 */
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

    /** @param CastingInput|null $casting */
    public function start(string $owner, string $media, string $language, string $key, ?string $waterbodyId = null, ?array $casting = null): Operation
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
        $castingSha = $casting === null ? null : hash('sha256', json_encode($casting, JSON_THROW_ON_ERROR));
        if ($existing = $this->operations->findRequest($owner, PhotoAnalysisHandler::TYPE, $key)) {
            if (($existing->payload['media_id'] ?? null) !== $media
                || ($existing->payload['language'] ?? null) !== $language
                || ($existing->payload['waterbody_id'] ?? null) !== $waterbodyId
                || ($existing->payload['casting_sha256'] ?? null) !== $castingSha) {
                throw ApiException::of(ErrorCode::IdempotencyKeyReused);
            }

            return $this->operations->start($owner, PhotoAnalysisHandler::TYPE, $existing->payload, $key);
        }
        if ($this->config->get('photo_analysis.enabled') !== true) {
            throw new AiUnavailable();
        }
        $contract = $this->contract($this->plan->configurations(AiTaskType::PhotoAnalysis));
        $supportsCasting = $contract !== PhotoAnalysisHandler::INPUT_CONTRACT;
        if ($casting !== null && ! $supportsCasting) {
            throw new AiUnavailable();
        }
        if ($contract !== PhotoAnalysisHandler::COVERAGE_INPUT_CONTRACT) {
            foreach ($casting['candidates'] ?? [] as $candidate) {
                if (isset($candidate['partial_depth_coverage'])) {
                    throw new AiUnavailable();
                }
            }
        }
        $projection = $this->photos->project($owner, $media);
        $payload = [
            'waterbody_id' => $waterbodyId,
            'media_id' => $media,
            'language' => $language,
            'source_sha256' => $projection->sourceSha256,
            'projection_sha256' => $projection->sha256,
            'projection_revision' => $projection->revision,
        ];
        if ($supportsCasting) {
            $payload['input_contract'] = $contract;
            $payload['casting_sha256'] = $castingSha;
        }
        $candidateFacts = [];
        if ($supportsCasting) {
            $candidates = [];
            foreach ($casting['candidates'] ?? [] as $i => $candidate) {
                $candidates[] = ['id' => 'zone_' . ($i + 1), ...$candidate];
            }
            $candidateFacts = [
                'casting_method' => $casting['method'] ?? null,
                'target_species' => $casting['target_species'] ?? null,
                'casting_candidates' => $candidates,
            ];
        }
        $at = now('UTC')->toDateTimeImmutable();
        $input = json_encode([
            'schema_version' => $contract,
            'task_type' => AiTaskType::PhotoAnalysis->value,
            'grid' => PhotoAnalysisHandler::GRID,
            'language' => $language,
            'facts' => $this->facts($waterbodyId, $at),
            'relevant_history' => [],
            'tackle' => [],
            'constraints' => [],
            'photos' => [['id' => $media, 'media_type' => $projection->mime, 'sha256' => $projection->sourceSha256]],
            ...$candidateFacts,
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
    private function contract(iterable $configurations): string
    {
        $contract = null;
        foreach ($configurations as $configuration) {
            $input = $configuration->inputContractVersion;
            if (! $configuration->acceptsImages
                || $configuration->outputContractVersion !== PhotoAnalysisHandler::outputContract($input)
                || ($contract !== null && $input !== $contract)) {
                throw new AiUnavailable();
            }
            $contract = $input;
        }
        if ($contract === null) {
            throw new AiUnavailable();
        }
        return $contract;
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
