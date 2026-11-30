<?php

declare(strict_types=1);

namespace App\Modules\Provider\Application;

use App\Shared\Contracts\Providers\ProviderDefinition;
use Carbon\CarbonImmutable;
use Illuminate\Database\ConnectionInterface;

/**
 * `provider_requests` (each attempt) and `provider_usage` (daily totals for quotas and cost
 * reports). Only the provider, operation, outcome, timing and the error class are stored —
 * never coordinates or user data.
 */
final readonly class ProviderJournal
{
    public const string SUCCESS = 'success';

    public const string FAILURE = 'failure';

    public const string SKIPPED = 'skipped';

    public function __construct(private ConnectionInterface $db) {}

    public function record(
        ProviderDefinition $provider,
        string $operation,
        string $outcome,
        ?string $reason = null,
        int $attempt = 0,
        int $durationMs = 0,
        ?string $error = null,
    ): void {
        $now = CarbonImmutable::now('UTC');
        $this->db->table('provider_requests')->insert([
            'provider_id' => $provider->id,
            'kind' => $provider->kind->value,
            'operation' => mb_substr($operation, 0, 64),
            'outcome' => $outcome,
            'reason' => $reason,
            'attempt' => $attempt,
            'duration_ms' => $durationMs,
            'error' => $error === null ? null : mb_substr($error, 0, 255),
            'created_at' => $now,
        ]);
        $this->db->statement(
            'INSERT INTO provider_usage (provider_id, day, requests, failures, skipped) VALUES (?, ?, ?, ?, ?)
             ON CONFLICT (provider_id, day) DO UPDATE SET requests = provider_usage.requests + EXCLUDED.requests,
                failures = provider_usage.failures + EXCLUDED.failures, skipped = provider_usage.skipped + EXCLUDED.skipped',
            [$provider->id, $now->toDateString(), $outcome === self::SKIPPED ? 0 : 1, $outcome === self::FAILURE ? 1 : 0, $outcome === self::SKIPPED ? 1 : 0],
        );
    }

    /** Requests actually sent to the provider today (UTC). */
    public function requestsToday(string $provider): int
    {
        $value = $this->db->table('provider_usage')
            ->where('provider_id', $provider)
            ->where('day', CarbonImmutable::now('UTC')->toDateString())
            ->value('requests');

        return is_numeric($value) ? (int) $value : 0;
    }

    public function prune(int $days): int
    {
        return $this->db->table('provider_requests')->where('created_at', '<', CarbonImmutable::now('UTC')->subDays($days))->delete();
    }
}
