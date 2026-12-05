<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use Illuminate\Database\ConnectionInterface;
use InvalidArgumentException;
use Psr\Log\LoggerInterface;
use stdClass;

/**
 * The on-demand depth grid queue: requests from the app, state for the API and import of
 * grids computed by the depth-worker (docs/BATHYMETRY.md, "Расчёт по запросу").
 */
final readonly class DepthGridRequests
{
    /** A computed or empty waterbody is recomputed on request at most this often. */
    public const int RECOMPUTE_AFTER_DAYS = 90;

    /** Waiting work above this size refuses new waterbodies, so the queue cannot be flooded. */
    public const int MAX_QUEUED = 2000;

    public function __construct(
        private ConnectionInterface $db,
        private DepthGridImporter $importer,
        private LoggerInterface $log,
    ) {}

    public function exists(string $waterbody): bool
    {
        return $this->db->selectOne('SELECT 1 AS found FROM waterbodies WHERE id = ?', [$waterbody]) instanceof stdClass;
    }

    /**
     * Queues a waterbody (idempotent). Null when the waterbody does not exist.
     *
     * @return 'pending'|'available'|'unavailable'|'busy'|null
     */
    public function request(string $waterbody): ?string
    {
        return $this->db->transaction(function () use ($waterbody): ?string {
            if (! $this->db->selectOne('SELECT 1 AS found FROM waterbodies WHERE id = ?', [$waterbody]) instanceof stdClass) {
                return null;
            }
            $this->db->selectOne("SELECT pg_advisory_xact_lock(hashtext('fishtactix-depth-grid-queue'))");
            $row = $this->db->selectOne('SELECT status, finished_at, next_attempt_at FROM depth_grid_requests WHERE waterbody_id = ? FOR UPDATE', [$waterbody]);
            $grid = $this->db->selectOne(
                'SELECT processing->>\'relief_version\' AS relief_version FROM waterbody_depth_grids WHERE waterbody_id = ? AND tile_key IS NULL ORDER BY part LIMIT 1',
                [$waterbody],
            );
            $hasGrid = $grid instanceof stdClass;
            if ($row instanceof stdClass) {
                $status = is_string($row->status) ? $row->status : '';
                if (in_array($status, ['queued', 'running', 'computed'], true)) {
                    return 'pending';
                }
                $retry = match ($status) {
                    'failed' => $this->passed($row->next_attempt_at),
                    'done' => ($grid instanceof stdClass && $grid->relief_version !== (string) GridRelief::VERSION)
                        || $this->olderThanDays($row->finished_at, self::RECOMPUTE_AFTER_DAYS),
                    default => $this->olderThanDays($row->finished_at, self::RECOMPUTE_AFTER_DAYS),
                };
                if (! $retry) {
                    return $hasGrid ? 'available' : ($status === 'failed' ? 'pending' : 'unavailable');
                }
            }
            $queued = $this->db->selectOne("SELECT (SELECT count(*) FROM depth_grid_requests WHERE status = 'queued') + (SELECT count(*) FROM depth_tile_requests WHERE status = 'queued') AS n");
            if ($queued instanceof stdClass && is_numeric($queued->n) && (int) $queued->n >= self::MAX_QUEUED) {
                return 'busy';
            }
            $this->db->statement(
                "INSERT INTO depth_grid_requests (waterbody_id, status, requested_at) VALUES (?, 'queued', now())
                 ON CONFLICT (waterbody_id) DO UPDATE SET status = 'queued', requested_at = now(), result = NULL,
                    result_sha256 = NULL, error = NULL,
                    attempts = CASE WHEN depth_grid_requests.status = 'failed' THEN depth_grid_requests.attempts ELSE 0 END",
                [$waterbody],
            );

            return 'pending';
        });
    }

    /** @return 'not_computed'|'pending'|'unavailable'|'done' */
    public function state(string $waterbody): string
    {
        $row = $this->db->selectOne('SELECT status FROM depth_grid_requests WHERE waterbody_id = ?', [$waterbody]);
        if (! $row instanceof stdClass) {
            return 'not_computed';
        }

        return match (is_string($row->status) ? $row->status : '') {
            'queued', 'running', 'computed', 'failed' => 'pending',
            'unavailable' => 'unavailable',
            default => 'done',
        };
    }

    /**
     * Imports grids the worker computed. One waterbody per transaction, so one bad
     * result never blocks the others.
     *
     * @return array{imported: int, failed: int}
     */
    public function importComputed(int $limit = 20): array
    {
        $imported = 0;
        $failed = 0;
        $ids = $this->db->select("SELECT waterbody_id FROM depth_grid_requests WHERE status = 'computed' ORDER BY finished_at LIMIT ?", [$limit]);
        foreach ($ids as $id) {
            if (! $id instanceof stdClass || ! is_string($id->waterbody_id)) {
                continue;
            }
            $row = $this->db->selectOne("SELECT result, result_sha256 FROM depth_grid_requests WHERE waterbody_id = ? AND status = 'computed'", [$id->waterbody_id]);
            if (! $row instanceof stdClass) {
                continue;
            }
            try {
                $result = is_string($row->result) ? $row->result : '';
                if (! is_string($row->result_sha256) || ! hash_equals($row->result_sha256, hash('sha256', $result))) {
                    throw new InvalidArgumentException('Computed grid checksum mismatch.');
                }
                $this->importer->import(explode("\n", $result), $row->result_sha256);
                $this->db->update("UPDATE depth_grid_requests SET status = 'done', result = NULL, error = NULL WHERE waterbody_id = ?", [$id->waterbody_id]);
                $imported++;
            } catch (InvalidArgumentException $error) {
                // The worker's output failed the importer's checks: keep it out of the product.
                $this->db->update(
                    "UPDATE depth_grid_requests SET status = 'failed', result = NULL, error = ?,
                        next_attempt_at = now() + CASE WHEN attempts >= 3 THEN interval '7 days' ELSE interval '1 hour' END
                     WHERE waterbody_id = ?",
                    [mb_substr($error->getMessage(), 0, 500), $id->waterbody_id],
                );
                $this->log->warning('Computed depth grid rejected', ['waterbody' => $id->waterbody_id, 'error' => $error->getMessage()]);
                $failed++;
            }
        }
        // Builds whose waterbodies were all rebuilt under a newer id carry no tiles any more.
        $this->db->delete('DELETE FROM depth_grid_builds b WHERE NOT EXISTS (SELECT 1 FROM waterbody_depth_grids g WHERE g.build_id = b.id)');

        return ['imported' => $imported, 'failed' => $failed];
    }

    private function passed(mixed $at): bool
    {
        return ! is_string($at) || strtotime($at) <= time();
    }

    private function olderThanDays(mixed $at, int $days): bool
    {
        return ! is_string($at) || strtotime($at) <= time() - $days * 86400;
    }
}
