<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Shared\Contracts\Workloads\WorkloadMetrics;
use Illuminate\Contracts\Config\Repository as Config;
use Illuminate\Database\ConnectionInterface;
use stdClass;

final readonly class DepthWorkload implements WorkloadMetrics
{
    public function __construct(private ConnectionInterface $db, private Config $config) {}

    /**
     * Called with the shared depth admission lock held and before writing a queue row.
     *
     * @return 'busy'|'quota_exhausted'|null null means the job may be queued
     */
    public function admit(string $actor, bool $newCalculation): ?string
    {
        $metrics = $this->db->selectOne(<<<'SQL'
            SELECT (SELECT count(*) FROM depth_grid_requests WHERE status IN ('queued', 'running', 'computed'))
                 + (SELECT count(*) FROM depth_tile_requests WHERE status IN ('queued', 'running', 'computed')) AS outstanding,
                EXISTS (SELECT 1 FROM depth_provider_circuit WHERE open_until > now()) AS circuit_open
            SQL);
        if (! $metrics instanceof stdClass || ! is_numeric($metrics->outstanding)
            || (int) $metrics->outstanding >= DepthGridRequests::MAX_QUEUED || $metrics->circuit_open === true) {
            return 'busy';
        }
        if (! $newCalculation) {
            return null;
        }

        $day = now('UTC')->toDateString();
        $hash = hash_hmac('sha256', 'depth:' . $day . ':' . $actor, $this->config->string('app.key'));
        $usage = $this->db->selectOne(<<<'SQL'
            SELECT coalesce(sum(admitted), 0) AS total,
                coalesce(sum(admitted) FILTER (WHERE actor_hash = ?), 0) AS actor_total
            FROM depth_daily_admissions WHERE day = ?::date
            SQL, [$hash, $day]);
        if (! $usage instanceof stdClass || ! is_numeric($usage->total) || ! is_numeric($usage->actor_total)
            || (int) $usage->total >= $this->config->integer('workloads.depth_daily_server_limit')
            || (int) $usage->actor_total >= $this->config->integer('workloads.depth_daily_actor_limit')) {
            return 'quota_exhausted';
        }
        $this->db->statement(<<<'SQL'
            INSERT INTO depth_daily_admissions (day, actor_hash, admitted) VALUES (?::date, ?, 1)
            ON CONFLICT (day, actor_hash) DO UPDATE SET admitted = depth_daily_admissions.admitted + 1
            SQL, [$day, $hash]);

        return null;
    }

    public function prune(): void
    {
        $this->db->table('depth_daily_admissions')->where('day', '<', now('UTC')->subDays(2)->toDateString())->delete();
        $this->db->table('depth_daily_starts')->where('day', '<', now('UTC')->subDays(2)->toDateString())->delete();
    }

    public function workloadMetrics(): array
    {
        $counts = $this->db->selectOne(<<<'SQL'
            SELECT count(*) FILTER (WHERE status = 'queued') AS pending,
                count(*) FILTER (WHERE status = 'running') AS running,
                count(*) FILTER (WHERE status = 'computed') AS awaiting_import,
                count(*) FILTER (WHERE status = 'failed' AND finished_at >= now() - interval '1 hour') AS failed_last_hour,
                coalesce(extract(epoch from now() - min(requested_at) FILTER (WHERE status IN ('queued', 'computed'))), 0)::bigint AS oldest_pending_seconds,
                EXISTS (SELECT 1 FROM depth_provider_circuit WHERE open_until > now()) AS circuit_open,
                (SELECT coalesce(sum(admitted), 0) FROM depth_daily_admissions WHERE day = (now() AT TIME ZONE 'UTC')::date) AS admitted_today,
                (SELECT coalesce(sum(started), 0) FROM depth_daily_starts WHERE day = (now() AT TIME ZONE 'UTC')::date) AS started_today
            FROM (
                SELECT status, requested_at, finished_at FROM depth_grid_requests WHERE status IN ('queued', 'running', 'computed', 'failed')
                UNION ALL
                SELECT status, requested_at, finished_at FROM depth_tile_requests WHERE status IN ('queued', 'running', 'computed', 'failed')
            ) AS jobs
            SQL);
        $counts = $counts instanceof stdClass ? (array) $counts : [];
        $metrics = [
            'circuit_open' => ($counts['circuit_open'] ?? false) === true,
            'limit' => DepthGridRequests::MAX_QUEUED,
            'daily_limit' => $this->config->integer('workloads.depth_daily_server_limit'),
        ];
        foreach (['pending', 'running', 'awaiting_import', 'failed_last_hour', 'oldest_pending_seconds', 'admitted_today', 'started_today'] as $key) {
            $value = $counts[$key] ?? null;
            $metrics[$key] = is_numeric($value) ? max(0, (int) $value) : 0;
        }

        return ['depth' => $metrics];
    }
}
