<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Application\Ranking;

use App\Modules\Recommendation\Domain\Models\WaterbodyRankingInput;
use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiTaskPlan;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\Operations;
use App\Shared\Infrastructure\Operations\Operation;
use Carbon\CarbonImmutable;
use Illuminate\Contracts\Config\Repository;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

final readonly class WaterbodyRankings
{
    public function __construct(
        private RankingFactCollector $facts,
        private WaterbodyRankingCache $cache,
        private AiTaskPlan $plan,
        private Operations $operations,
        private Repository $config,
    ) {}

    /** @param array{waterbody_ids: list<string>, date: string, timezone: string, language: string} $scope
     * @return array<string, mixed>|null
     */
    public function read(string $userId, array $scope): ?array
    {
        try {
            $configurations = $this->configurations();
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
                return WaterbodyRankingDelivery::result($checked, $configuration->version, true, $input);
            }
        }
        return null;
    }

    /** @param array{waterbody_ids: list<string>, date: string, timezone: string, language: string} $scope
     * @return Operation|array<string, mixed>
     */
    public function generate(string $userId, array $scope, string $requestKey): Operation|array
    {
        // Resolve a durable repeat before consulting fresh weather or a potentially changed configuration.
        if ($this->operations->findRequest($userId, WaterbodyRankingHandler::TYPE, $requestKey) !== null) {
            return $this->operations->start($userId, WaterbodyRankingHandler::TYPE, $scope, $requestKey);
        }
        $configurations = $this->configurations();
        $input = $this->input($userId, $scope);
        $cached = $this->cached($userId, $input, $configurations);
        if ($cached !== null) {
            return $cached;
        }
        if ($this->config->get('recommendation.ranking_enabled') !== true) {
            throw new AiUnavailable();
        }
        return DB::transaction(function () use ($userId, $scope, $requestKey, $input): Operation {
            $operation = $this->operations->start($userId, WaterbodyRankingHandler::TYPE, $scope, $requestKey);
            WaterbodyRankingInput::query()->firstOrCreate(
                ['operation_id' => $operation->id],
                ['user_id' => $userId, 'input_json' => $input, 'created_at' => CarbonImmutable::now('UTC')],
            );
            return $operation;
        });
    }

    /** @param array{waterbody_ids: list<string>, date: string, timezone: string, language: string} $scope */
    private function input(string $userId, array $scope): string
    {
        return $this->facts->collect($userId, $scope['waterbody_ids'], $scope['date'], $scope['timezone'], $scope['language']);
    }

    /** @return non-empty-list<\App\Shared\Contracts\Ai\AiTaskConfiguration> */
    private function configurations(): array
    {
        $configurations = $this->plan->configurations(AiTaskType::WaterbodyAnalysis);
        foreach ($configurations as $configuration) {
            if ($configuration->inputContractVersion !== 'ai-ranking-input/v1' || $configuration->outputContractVersion !== 'ai-ranking-output/v1') {
                throw new AiUnavailable();
            }
        }
        return $configurations;
    }
}
