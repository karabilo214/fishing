<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Application;

use App\Modules\Recommendation\Application\Cache\DailyRecommendationCache;
use App\Modules\Recommendation\Domain\Models\DailyRecommendationInput;
use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiGeneration;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiRequestBusy;
use App\Shared\Contracts\Ai\AiTaskPlan;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\QuotaResultAccounting;
use App\Shared\Contracts\Quota\QuotaCharge;
use Carbon\CarbonImmutable;
use DateTimeImmutable;
use Illuminate\Contracts\Config\Repository;
use Illuminate\Support\Facades\DB;
use stdClass;

final readonly class DailyRecommendationHandler implements QuotaResultAccounting
{
    public const string TYPE = 'ai.daily_recommendation';

    public function __construct(
        private DailyRecommendationDelivery $delivery,
        private DailyRecommendationCache $cache,
        private AiGeneration $generation,
        private AiTaskPlan $plan,
        private AiTaskRegistry $registry,
        private AiAnswerValidation $validation,
        private Repository $config,
        private AiJsonContracts $contracts,
    ) {}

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
        // A context lock prevents parallel model calls for the same owner/day/waterbody.
        $lock = 'daily-recommendation:' . strtolower($context->userId) . ':' . hash('sha256', json_encode($context->payload, JSON_THROW_ON_ERROR));
        $row = DB::selectOne('SELECT pg_try_advisory_lock(hashtextextended(?, 3)) AS acquired', [$lock], false);
        if (! $row instanceof stdClass || $row->acquired !== true) {
            throw new AiRequestBusy();
        }
        try {
            $stored = $this->stored($context);
            $configurations = DailyRecommendationContract::configurations($this->plan->configurations(AiTaskType::DailyRecommendation), DailyRecommendationContract::selected($stored->input_json), DailyRecommendationContract::version($stored->input_json));
            foreach ($configurations as $configuration) {
                $checked = $this->cache->read($configuration, $context, $stored->input_json);
                if ($checked !== null) {
                    return ['task_version' => $configuration->version, 'answer' => $checked->json(), 'cached' => true];
                }
            }
            if ($this->config->get('recommendation.generation_enabled') !== true) {
                throw new AiUnavailable();
            }
            $this->requireUnexpiredSnapshot($this->contracts->input($configurations[0], $stored->input_json));
            $generated = $this->generation->generate(AiTaskType::DailyRecommendation, $context, $stored->input_json);
            $configuration = $this->registry->resolve(AiTaskType::DailyRecommendation, $generated->taskVersion);
            $checked = $this->validation->validate($configuration, $context, $stored->input_json, $generated->answer->json());
            // Persist before publishing a cache entry: a retried generating operation still consumes one unit.
            $stored->generated = true;
            $stored->save();
            $this->cache->store($configuration, $context, $stored->input_json, $checked->json());
            return ['task_version' => $configuration->version, 'answer' => $checked->json(), 'cached' => false];
        } finally {
            DB::selectOne('SELECT pg_advisory_unlock(hashtextextended(?, 3))', [$lock], false);
        }
    }

    public function validateResult(OperationContext $context, array $result): array
    {
        if (! is_string($result['task_version'] ?? null) || ! is_string($result['answer'] ?? null) || ! is_bool($result['cached'] ?? null)) {
            throw new AiUnavailable();
        }
        $stored = $this->stored($context);
        $checked = $this->validation->validate(
            $this->registry->resolve(AiTaskType::DailyRecommendation, $result['task_version']),
            $context,
            $stored->input_json,
            $result['answer'],
        );
        return [...$this->delivery->result($context->userId, $checked, $result['task_version'], $result['cached'], $stored->input_json), 'quota_units' => $stored->generated ? 1 : 0];
    }

    public function consumesQuota(OperationContext $context, array $result): bool
    {
        return ($result['quota_units'] ?? null) === 1;
    }

    private function requireUnexpiredSnapshot(stdClass $input): void
    {
        $facts = $input->facts;
        if (! $facts instanceof stdClass || ! is_string($facts->collected_at) || ! $facts->sections instanceof stdClass) {
            throw new AiUnavailable();
        }
        $collected = new DateTimeImmutable($facts->collected_at);
        $now = CarbonImmutable::now('UTC');
        foreach (get_object_vars($facts->sections) as $section) {
            if (! $section instanceof stdClass || ! is_array($section->sources)) {
                throw new AiUnavailable();
            }
            foreach ([$section, ...$section->sources] as $source) {
                if ($source instanceof stdClass && is_string($source->expires_at ?? null)) {
                    $expiry = new DateTimeImmutable($source->expires_at);
                    if ($expiry > $collected && $expiry <= $now) {
                        throw new AiUnavailable();
                    }
                }
            }
        }
    }

    private function stored(OperationContext $context): DailyRecommendationInput
    {
        return DailyRecommendationInput::query()->where('user_id', $context->userId)->findOrFail($context->operationId);
    }
}
