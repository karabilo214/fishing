<?php

declare(strict_types=1);

namespace Tests\Support;

use App\Modules\Ai\Application\TaskRegistry;
use App\Modules\Ai\Domain\RegistryManifest;
use App\Shared\Contracts\Ai\AiTaskType;

final class AiGatewayFixture
{
    /** @return array<string, mixed> */
    public static function manifest(AiTaskType $task = AiTaskType::SessionSummary): array
    {
        return [
            'schema_version' => 'ai-registry/v1',
            'models' => [
                ['key' => 'gateway-primary', 'provider' => 'fixture-primary', 'remote_model' => 'primary-snapshot', 'accepts_images' => true, 'max_output_tokens' => 4096],
                ['key' => 'gateway-fallback', 'provider' => 'fixture-fallback', 'remote_model' => 'fallback-snapshot', 'accepts_images' => true, 'max_output_tokens' => 4096],
            ],
            'instructions' => [['task_type' => $task->value, 'version' => 'gateway/v1', 'body' => 'Test fixture instruction.']],
            'tasks' => [
                ['task_type' => $task->value, 'version' => 'primary/v1', 'model_key' => 'gateway-primary', 'instruction_version' => 'gateway/v1', 'input_contract_version' => 'ai-input/v1', 'output_contract_version' => 'ai-output/v2', 'max_output_tokens' => 1024],
                ['task_type' => $task->value, 'version' => 'fallback/v1', 'model_key' => 'gateway-fallback', 'instruction_version' => 'gateway/v1', 'input_contract_version' => 'ai-input/v1', 'output_contract_version' => 'ai-output/v2', 'max_output_tokens' => 512],
            ],
        ];
    }

    /** @param array<string, mixed> $manifest */
    public static function register(array $manifest): void
    {
        config(['ai.budget' => self::budget()]);
        foreach (($manifest['models'] ?? []) as $model) {
            config(['ai.budget.estimates.' . $model['key'] => ['version' => 'fixture/v1', 'ceiling' => '1000']]);
        }
        app(TaskRegistry::class)->import(RegistryManifest::fromJson(json_encode($manifest, JSON_THROW_ON_ERROR)));
    }

    /** Synthetic test amounts, never an active provider price. @return array<string, mixed> */
    public static function budget(): array
    {
        return ['enabled' => true, 'currency' => 'USD', 'daily' => '999999999999999999999999', 'monthly' => '999999999999999999999999', 'disabled_tasks' => [],
            'estimates' => ['gateway-primary' => ['version' => 'fixture/v1', 'ceiling' => '1000'], 'gateway-fallback' => ['version' => 'fixture/v1', 'ceiling' => '1000']]];
    }

    public static function output(AiTaskType $task = AiTaskType::SessionSummary): string
    {
        $output = AiContractFixture::output($task);
        $output['schema_version'] = 'ai-output/v2';
        $output['fact_claims'] = [];
        $output['recommendations'][0]['fact_claim_ids'] = [];
        return AiContractFixture::json($output);
    }

    /** @return array<string, mixed> */
    public static function policy(): array
    {
        return ['primary_version' => 'primary/v1', 'fallback_version' => 'fallback/v1', 'attempt_timeout_seconds' => 15, 'total_timeout_seconds' => 40];
    }
}
