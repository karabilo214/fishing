<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Application;

use App\Modules\Recommendation\Application\Cache\DailyRecommendationCache;
use App\Modules\Recommendation\Domain\Models\DailyRecommendationInput;
use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiTaskPlan;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\Operations;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use App\Shared\Infrastructure\Operations\Operation;
use Carbon\CarbonImmutable;
use Illuminate\Contracts\Config\Repository;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

final readonly class DailyRecommendations
{
    public function __construct(
        private DailyRecommendationDelivery $delivery,
        private DailyFactCollector $facts,
        private DailyRecommendationCache $cache,
        private AiTaskPlan $plan,
        private Operations $operations,
        private Repository $config,
        private \App\Shared\Contracts\Tackle\OwnedTackle $tackle,
    ) {}

    /** @param array{waterbody_id: string, date: string, timezone: string, language: string, selected_point?: array{latitude: float, longitude: float}} $scope
     * @return array<string, mixed>|null
     */
    public function read(string $userId, array $scope): ?array
    {
        try {
            $configurations = DailyRecommendationContract::configurations($this->plan->configurations(AiTaskType::DailyRecommendation), isset($scope['selected_point']));
        } catch (AiUnavailable|AiConfigurationUnavailable) {
            return null;
        }
        return $this->cached($userId, $this->input($userId, $scope), $configurations);
    }

    /** @param non-empty-list<\App\Shared\Contracts\Ai\AiTaskConfiguration> $configurations
     * @return array<string, mixed>|null
     */
    private function cached(string $userId, string $input, array $configurations): ?array
    {
        foreach ($configurations as $configuration) {
            $checked = $this->cache->read($configuration, new OperationContext((string) Str::uuid(), $userId, []), $input);
            if ($checked !== null) {
                return $this->delivery->result($userId, $checked, $configuration->version, true, $input);
            }
        }
        return null;
    }

    /** @param array{waterbody_id: string, date: string, timezone: string, language: string, selected_point?: array{latitude: float, longitude: float}} $scope
     * @return Operation|array<string, mixed>
     */
    public function generate(string $userId, array $scope, string $requestKey): Operation|array
    {
        // Resolve a durable repeat before consulting fresh weather or a potentially changed configuration.
        if ($this->operations->findRequest($userId, DailyRecommendationHandler::TYPE, $requestKey) !== null) {
            return $this->operations->start($userId, DailyRecommendationHandler::TYPE, $this->operationScope($scope), $requestKey);
        }
        $configurations = DailyRecommendationContract::configurations($this->plan->configurations(AiTaskType::DailyRecommendation), isset($scope['selected_point']));
        $input = $this->input($userId, $scope);
        $cached = $this->cached($userId, $input, $configurations);
        if ($cached !== null) {
            return $cached;
        }
        if ($this->config->get('recommendation.generation_enabled') !== true) {
            throw new AiUnavailable();
        }
        return DB::transaction(function () use ($userId, $scope, $requestKey, $input): Operation {
            $operation = $this->operations->start($userId, DailyRecommendationHandler::TYPE, $this->operationScope($scope), $requestKey);
            DailyRecommendationInput::query()->firstOrCreate(
                ['operation_id' => $operation->id],
                ['user_id' => $userId, 'input_json' => $input, 'created_at' => CarbonImmutable::now('UTC')],
            );
            return $operation;
        });
    }

    /** @param array{waterbody_id: string, date: string, timezone: string, language: string, selected_point?: array{latitude: float, longitude: float}} $scope */
    private function input(string $userId, array $scope): string
    {
        /** @var array{sections:array<string,mixed>} $facts */
        $facts = $this->facts->collect(new DailyFactsRequest(
            $scope['waterbody_id'],
            $scope['date'],
            $scope['timezone'],
            CarbonImmutable::now('UTC')->toDateTimeImmutable(),
            $userId,
            isset($scope['selected_point']) ? new GeoPoint($scope['selected_point']['latitude'], $scope['selected_point']['longitude']) : null,
        ));
        $inventory = $this->tackle->snapshot($userId);
        $facts['sections']['tackle'] = $inventory->facts()->toArray(CarbonImmutable::now('UTC')->toDateTimeImmutable());
        return json_encode(['schema_version' => isset($scope['selected_point']) ? DailyRecommendationContract::SELECTED_POINT : 'ai-input/v1', 'task_type' => AiTaskType::DailyRecommendation->value, 'language' => $scope['language'], 'facts' => $facts,
            'relevant_history' => [], 'tackle' => $inventory->contextRecords(), 'constraints' => [], 'photos' => []], JSON_THROW_ON_ERROR);
    }

    /**
     * Coordinates remain in the encrypted snapshot, never the operation JSON.
     * @param array{waterbody_id: string, date: string, timezone: string, language: string, selected_point?: array{latitude: float, longitude: float}} $scope
     * @return array<string, mixed>
     */
    private function operationScope(array $scope): array
    {
        if (isset($scope['selected_point'])) {
            $point = $scope['selected_point'];
            $scope['selected_point_digest'] = hash('sha256', json_encode([
                $point['latitude'] === 0.0 ? 0.0 : $point['latitude'],
                $point['longitude'] === 0.0 ? 0.0 : $point['longitude'],
            ], JSON_THROW_ON_ERROR));
            unset($scope['selected_point']);
        }
        return $scope;
    }
}
