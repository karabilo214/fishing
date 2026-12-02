<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Http;

use App\Shared\Contracts\Ai\AiUsageReport;
use App\Shared\Contracts\Ai\AiUsageUnit;
use SensitiveParameter;
use stdClass;

/** Only explicitly reported nonnegative integers; no inferred totals, prices or currency amounts. */
final class ProviderUsage
{
    public static function openAi(#[SensitiveParameter] mixed $usage): ?AiUsageReport
    {
        return self::read($usage, [
            'input_tokens' => ['input_tokens', 'token'], 'output_tokens' => ['output_tokens', 'token'], 'total_tokens' => ['total_tokens', 'token'],
            'cached_input_tokens' => ['input_tokens_details.cached_tokens', 'token'], 'cache_write_input_tokens' => ['input_tokens_details.cache_write_tokens', 'token'],
            'reasoning_tokens' => ['output_tokens_details.reasoning_tokens', 'token'],
        ]);
    }
    public static function anthropic(#[SensitiveParameter] mixed $usage): ?AiUsageReport
    {
        return self::read($usage, [
            'input_tokens' => ['input_tokens', 'token'], 'output_tokens' => ['output_tokens', 'token'],
            'cache_creation_input_tokens' => ['cache_creation_input_tokens', 'token'], 'cache_read_input_tokens' => ['cache_read_input_tokens', 'token'],
            'cache_creation_1h_input_tokens' => ['cache_creation.ephemeral_1h_input_tokens', 'token'],
            'cache_creation_5m_input_tokens' => ['cache_creation.ephemeral_5m_input_tokens', 'token'],
            'web_search_requests' => ['server_tool_use.web_search_requests', 'request'], 'web_fetch_requests' => ['server_tool_use.web_fetch_requests', 'request'],
        ]);
    }
    /** @param array<string, array{string, string}> $meters */
    private static function read(#[SensitiveParameter] mixed $usage, array $meters): ?AiUsageReport
    {
        if (! $usage instanceof stdClass) {
            return null;
        }
        $units = [];
        foreach ($meters as $meter => [$path, $unit]) {
            $value = $usage;
            foreach (explode('.', $path) as $key) {
                $value = $value instanceof stdClass ? ($value->{$key} ?? null) : null;
            }
            if (is_int($value) && $value >= 0) {
                $units[] = new AiUsageUnit($meter, $value, $unit);
            }
        }
        return new AiUsageReport($units);
    }
}
