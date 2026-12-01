<?php

declare(strict_types=1);

namespace Tests\Support;

use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\AiTaskType;

final class AiContractFixture
{
    public const string ID = '11111111-1111-4111-8111-111111111111';

    public static function configuration(AiTaskType $task = AiTaskType::DailyRecommendation, string $input = 'ai-input/v1', string $output = 'ai-output/v1'): AiTaskConfiguration
    {
        return new AiTaskConfiguration(
            $task,
            'fixture/v1',
            'fixture-model',
            'fixture-provider',
            'fixture-snapshot',
            true,
            4096,
            'fixture/v1',
            'Test instruction.',
            hash('sha256', 'Test instruction.'),
            $input,
            $output,
            1024,
        );
    }

    /** @return array<string, mixed> */
    public static function input(AiTaskType $task = AiTaskType::DailyRecommendation): array
    {
        $facts = [
            'schema' => 'ai-facts/v1', 'collected_at' => '2026-12-01T12:00:00Z',
            'sections' => ['regulations' => [
                'status' => 'missing', 'data' => null, 'sources' => [], 'reason' => 'source_not_connected',
                'expires_at' => null, 'stale' => false,
            ]], 'gaps' => ['regulations'],
        ];
        if ($task === AiTaskType::DailyRecommendation) {
            $facts = [...$facts, 'schema' => 'daily-recommendation-facts/v1', 'waterbody_id' => self::ID,
                'date' => '2026-12-02', 'timezone' => 'Europe/Helsinki',
                'period' => ['start' => '2026-12-01T22:00:00+00:00', 'end_exclusive' => '2026-12-02T22:00:00+00:00'],
                'location_role' => 'catalogue_waterbody_reference_not_angler_position'];
        }
        return ['schema_version' => 'ai-input/v1', 'task_type' => $task->value, 'language' => 'uk', 'facts' => $facts,
            'relevant_history' => [], 'tackle' => [], 'constraints' => [], 'photos' => []];
    }

    /** @return array<string, mixed> */
    public static function output(AiTaskType $task = AiTaskType::DailyRecommendation): array
    {
        return ['schema_version' => 'ai-output/v1', 'task_type' => $task->value, 'status' => 'partial',
            'data_quality' => 'partial', 'recommendations' => [[
                'id' => 'fixture-recommendation', 'title' => 'Check local rules', 'reason' => 'Rules are unavailable.',
                'confidence' => null, 'source_ids' => [], 'tackle_ids' => [], 'zone_ids' => [], 'warnings' => ['Legality is unconfirmed.'],
            ]], 'missing_data' => ['regulations'], 'valid_until' => null];
    }

    /** @param array<string, mixed> $document */
    public static function json(array $document): string
    {
        return json_encode($document, JSON_THROW_ON_ERROR);
    }
}
