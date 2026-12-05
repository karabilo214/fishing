<?php

declare(strict_types=1);

namespace App\Modules\PhotoAnalysis\Application;

use App\Modules\Auth\Contracts\Accounts;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\AiTaskPlan;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\FishingHistory\ActiveFishingAdvice;
use App\Shared\Contracts\Media\PrivateAiPhotos;
use App\Shared\Contracts\Operations\Operations;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Recommendation\DailyFacts;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use App\Shared\Contracts\Recommendation\FactSection;
use App\Shared\Contracts\Recommendation\IanaTimezone;
use App\Shared\Contracts\Recommendation\RecommendationWaterbodies;
use App\Shared\Contracts\Tackle\OwnedTackle;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use App\Shared\Infrastructure\Operations\Operation;
use DateTimeImmutable;
use DateTimeZone;
use Illuminate\Contracts\Config\Repository;
use Illuminate\Contracts\Encryption\Encrypter;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Database\QueryException;

/**
 * @phpstan-type CastingCandidate array{distance_min_m:int|float,distance_max_m:int|float,depth_min_m:int|float,depth_max_m:int|float|null,quality:int,partial_depth_coverage?:bool,polygon:list<list<int|float>>}
 * @phpstan-type ActivityInput list<array{species:string,index:float|int,regional:bool,physiology?:array<string,float|int>}>
 * @phpstan-type DepthBands list<array{from_m:int,to_m:int,min_m:float|int,max_m:float|int|null,cells:int}>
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
        private ActiveFishingAdvice $sessions,
        private OwnedTackle $tackle,
        private DailyFacts $dailyFacts,
    ) {}

    /**
     * @param CastingInput|null $casting
     * @param ActivityInput $activity
     * @param list<array{float|int,float|int}>|null $frameWaterPoints
     * @param DepthBands $depthBands
     * @param array{latitude:int|float,longitude:int|float}|null $forecastPoint
     */
    public function start(string $owner, ?string $media, string $language, string $key, ?string $waterbodyId = null, ?array $casting = null, array $activity = [], bool $includePriorities = false, ?string $session = null, array $depthBands = [], ?array $forecastPoint = null, bool $includePointReasons = false, bool $includePointTactics = false, ?string $targetSpecies = null, ?array $frameWaterPoints = null): Operation
    {
        $media = $media === null ? null : strtolower($media);
        $session = $session === null ? null : strtolower($session);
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
        $activitySha = $activity === [] ? null : hash('sha256', json_encode($activity, JSON_THROW_ON_ERROR));
        $depthSha = $depthBands === [] ? null : hash('sha256', json_encode($depthBands, JSON_THROW_ON_ERROR));
        $pointSha = $forecastPoint === null ? null : hash('sha256', json_encode($forecastPoint, JSON_THROW_ON_ERROR));
        $frameWaterSha = $frameWaterPoints === null ? null : hash('sha256', json_encode($frameWaterPoints, JSON_THROW_ON_ERROR));
        if ($existing = $this->operations->findRequest($owner, PhotoAnalysisHandler::TYPE, $key)) {
            if (($existing->payload['media_id'] ?? null) !== $media
                || ($existing->payload['language'] ?? null) !== $language
                || ($existing->payload['waterbody_id'] ?? null) !== $waterbodyId
                || ($existing->payload['frame_water_points_sha256'] ?? null) !== $frameWaterSha
                || ($existing->payload['casting_sha256'] ?? null) !== $castingSha
                || ($existing->payload['activity_sha256'] ?? null) !== $activitySha
                || ($existing->payload['depth_sha256'] ?? null) !== $depthSha
                || ($existing->payload['forecast_point_sha256'] ?? null) !== $pointSha
                || ($existing->payload['include_priorities'] ?? false) !== $includePriorities
                || ($existing->payload['include_point_reasons'] ?? false) !== $includePointReasons
                || ($existing->payload['include_point_tactics'] ?? false) !== $includePointTactics
                || ($existing->payload['target_species'] ?? null) !== $targetSpecies
                || ($existing->payload['session_id'] ?? null) !== $session) {
                throw ApiException::of(ErrorCode::IdempotencyKeyReused);
            }

            return $this->operations->start($owner, PhotoAnalysisHandler::TYPE, $existing->payload, $key);
        }
        if ($this->config->get('photo_analysis.enabled') !== true) {
            throw new AiUnavailable();
        }
        $contract = $this->contract($this->plan->configurations(AiTaskType::PhotoAnalysis));
        $withContext = $contract === PhotoAnalysisHandler::CONTEXT_INPUT_CONTRACT;
        if (($activity !== [] || $session !== null || $media === null || $frameWaterPoints !== null) && ! $withContext) {
            throw new AiUnavailable();
        }
        $supportsCasting = $contract !== PhotoAnalysisHandler::INPUT_CONTRACT;
        if ($casting !== null && ! $supportsCasting) {
            throw new AiUnavailable();
        }
        if (! in_array($contract, [PhotoAnalysisHandler::COVERAGE_INPUT_CONTRACT, PhotoAnalysisHandler::CONTEXT_INPUT_CONTRACT], true)) {
            foreach ($casting['candidates'] ?? [] as $candidate) {
                if (isset($candidate['partial_depth_coverage'])) {
                    throw new AiUnavailable();
                }
            }
        }
        if ($media === null && ($session === null || $casting !== null)) {
            throw ApiException::of(ErrorCode::Conflict);
        }
        $at = now('UTC')->toDateTimeImmutable();
        $sessionSource = $session === null ? null : $this->sessions->source($owner, $session, $at, $targetSpecies);
        if ($session !== null && $media !== null && !$this->sessions->hasPlacePhoto($owner, $session, $media)) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        $projection = $media === null ? null : $this->photos->project($owner, $media);
        $payload = [
            'waterbody_id' => $waterbodyId,
            'media_id' => $media,
            'language' => $language,
            'source_sha256' => $projection?->sourceSha256,
            'projection_sha256' => $projection?->sha256,
            'projection_revision' => $projection?->revision,
        ];
        if ($supportsCasting) {
            $payload['input_contract'] = $contract;
            $payload['casting_sha256'] = $castingSha;
        }
        if ($sessionSource !== null) {
            $payload['session_id'] = $session;
            $payload['source_revision'] = $sessionSource['revision'];
        }
        if ($includePriorities) {
            $payload['include_priorities'] = true;
        }
        if ($includePointReasons) {
            $payload['include_point_reasons'] = true;
        }
        if ($includePointTactics) {
            $payload['include_point_tactics'] = true;
        }
        if ($targetSpecies !== null) {
            $payload['target_species'] = $targetSpecies;
        }
        if ($activitySha !== null) {
            $payload['activity_sha256'] = $activitySha;
        }
        if ($frameWaterSha !== null) {
            $payload['frame_water_points_sha256'] = $frameWaterSha;
        }
        if ($depthSha !== null) {
            $payload['depth_sha256'] = $depthSha;
        }
        if ($pointSha !== null) {
            $payload['forecast_point_sha256'] = $pointSha;
        }
        $candidateFacts = [];
        if ($supportsCasting) {
            $candidates = [];
            foreach ($casting['candidates'] ?? [] as $i => $candidate) {
                $candidates[] = ['id' => 'zone_' . ($i + 1), ...$candidate];
            }
            $candidateFacts = [
                'casting_method' => $casting['method'] ?? null,
                'target_species' => $casting === null ? null : ($targetSpecies ?? ($casting['target_species'] ?? null)),
                'casting_candidates' => $candidates,
            ];
        }
        $facts = $this->facts($waterbodyId, $at, $withContext);
        $inventory = $sessionSource === null ? null : $this->tackle->snapshot($owner);
        if ($sessionSource !== null) {
            $facts['sections']['local_depth'] = ($depthBands === []
                ? FactSection::missing('no_local_depth_coverage')
                : FactSection::known(['bands' => $depthBands], [['id' => 'fishtactix_fused_depth_grid']], partialReason: 'partial_tile_coverage'))->toArray($at);
            $facts['gaps'][] = 'local_depth';
            $facts['sections']['session'] = FactSection::known($sessionSource['data'], [['id' => 'user_reported_active_session']])->toArray($at);
            if ($inventory !== null) {
                $facts['sections']['tackle'] = $inventory->facts()->toArray($at);
            }
            if ($waterbodyId !== null) {
                $initial = $sessionSource['input'];
                $zone = IanaTimezone::resolve($initial['timezone'] ?? null) ?? new DateTimeZone('UTC');
                $fix = $forecastPoint ?? (array) ($initial['section'] ?? $initial['point'] ?? []);
                $point = is_numeric($fix['latitude'] ?? null) && is_numeric($fix['longitude'] ?? null)
                    ? new GeoPoint((float) $fix['latitude'], (float) $fix['longitude']) : null;
                $daily = $this->dailyFacts->collect(new DailyFactsRequest($waterbodyId, $at->setTimezone($zone)->format('Y-m-d'), $zone->getName(), $at, $owner, $point));
                $sections = (array) ($daily['sections'] ?? []);
                $gaps = (array) ($daily['gaps'] ?? []);
                foreach (['weather', 'astronomy', 'weather_alerts'] as $name) {
                    if (isset($sections[$name])) {
                        $facts['sections'][$name] = $sections[$name];
                        if (in_array($name, $gaps, true)) {
                            $facts['gaps'][] = $name;
                        }
                    }
                }
            }
        }
        $input = json_encode([
            'schema_version' => $contract,
            'task_type' => AiTaskType::PhotoAnalysis->value,
            'grid' => PhotoAnalysisHandler::GRID,
            'language' => $language,
            'facts' => $facts,
            'relevant_history' => [],
            'tackle' => $inventory?->contextRecords() ?? [],
            'constraints' => [],
            'photos' => $projection === null ? [] : [['id' => $media, 'media_type' => $projection->mime, 'sha256' => $projection->sourceSha256]],
            ...($sessionSource === null ? [] : ['session_reference' => ['id' => $session, 'revision' => $sessionSource['revision']]]),
            ...$candidateFacts,
            ...($withContext ? ['activity' => $activity] : []),
            ...($frameWaterPoints === null ? [] : ['frame_water_points' => $frameWaterPoints]),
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
                || ! PhotoAnalysisHandler::supportsOutput($input, $configuration->outputContractVersion)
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

    /** @return array{schema:string,collected_at:string,waterbody_id:?string,sections:array<string,mixed>,gaps:list<string>} */
    private function facts(?string $waterbodyId, DateTimeImmutable $at, bool $withContext): array
    {
        $body = $waterbodyId === null ? null : $this->waterbodies->find($waterbodyId);
        if ($waterbodyId !== null && $body === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        $sections = [];
        $gaps = [];
        $selected = $body->sections ?? [];
        if ($withContext && $body !== null) {
            $source = $selected['waterbody'] ?? null;
            if ($source?->data !== null) {
                $selected['waterbody'] = FactSection::known([
                    ...$source->data,
                    'catalogue_latitude' => round($body->location->latitude, 1),
                    'catalogue_longitude' => round($body->location->longitude, 1),
                ], $source->sources, $source->expiresAt, $source->reason);
            }
            $selected['species'] = $body->photoSpecies ?? $selected['species'] ?? FactSection::missing('no_species_record');
        }
        foreach ($withContext ? ['waterbody', 'depths', 'species'] : ['waterbody', 'depths'] as $name) {
            $section = ($selected[$name] ?? FactSection::missing($waterbodyId === null ? 'waterbody_not_selected' : 'section_unavailable'))->toArray($at);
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
