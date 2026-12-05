<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use Illuminate\Database\ConnectionInterface;
use InvalidArgumentException;
use JsonException;
use Psr\Log\LoggerInterface;
use stdClass;

final readonly class DepthTileRequests
{
    public function __construct(
        private ConnectionInterface $db,
        private DepthGridImporter $importer,
        private LoggerInterface $log,
    ) {}

    /** @return 'pending'|'available'|'unavailable'|'busy' */
    public function request(string $waterbody, DepthTileKey $tile, bool $ready): string
    {
        return $this->db->transaction(function () use ($waterbody, $tile, $ready): string {
            // The cache and queue are shared by everyone requesting this public cell.
            $this->db->selectOne("SELECT pg_advisory_xact_lock(hashtext('fishtactix-depth-grid-queue'))");
            $row = $this->db->selectOne(<<<'SQL'
                SELECT status,
                    coalesce(next_attempt_at <= now(), true) AS can_retry,
                    coalesce(finished_at <= now() - interval '90 days', true) AS expired
                FROM depth_tile_requests WHERE waterbody_id = ? AND tile_key = ? FOR UPDATE
                SQL, [$waterbody, $tile->key]);
            if ($row instanceof stdClass) {
                if (in_array($row->status, ['queued', 'running', 'computed'], true)) {
                    return 'pending';
                }
                if ($row->status === 'failed' && $row->can_retry !== true) {
                    return 'pending';
                }
                if (in_array($row->status, ['done', 'unavailable'], true) && $row->expired !== true) {
                    return $ready ? 'available' : 'unavailable';
                }
            } elseif ($ready) {
                return 'available';
            }
            $count = $this->db->selectOne(<<<'SQL'
                SELECT (SELECT count(*) FROM depth_tile_requests WHERE status = 'queued')
                    + (SELECT count(*) FROM depth_grid_requests WHERE status = 'queued') AS n
                SQL);
            if ($count instanceof stdClass && is_numeric($count->n) && (int) $count->n >= DepthGridRequests::MAX_QUEUED) {
                return 'busy';
            }
            $this->db->statement(<<<'SQL'
                INSERT INTO depth_tile_requests (waterbody_id, tile_key, bounds, status, requested_at)
                VALUES (?, ?, ST_MakeEnvelope(?, ?, ?, ?, 4326), 'queued', now())
                ON CONFLICT (waterbody_id, tile_key) DO UPDATE SET status = 'queued', requested_at = now(),
                    started_at = NULL, next_attempt_at = NULL, result = NULL, result_sha256 = NULL, error = NULL,
                    attempts = CASE WHEN depth_tile_requests.status = 'failed' THEN depth_tile_requests.attempts ELSE 0 END
                SQL, [$waterbody, $tile->key, ...$tile->bounds()]);

            return 'pending';
        });
    }

    public function importComputed(int $limit = 20): void
    {
        for ($i = 0; $i < $limit; $i++) {
            $handled = $this->db->transaction(function (): bool {
                $row = $this->db->selectOne(<<<'SQL'
                    SELECT waterbody_id, tile_key, result, result_sha256 FROM depth_tile_requests
                    WHERE status = 'computed' ORDER BY finished_at FOR UPDATE SKIP LOCKED LIMIT 1
                    SQL);
                if (! $row instanceof stdClass || ! is_string($row->waterbody_id) || ! is_string($row->tile_key)) {
                    return false;
                }
                $identity = [$row->waterbody_id, $row->tile_key];
                try {
                    $tile = DepthTileKey::parse($row->tile_key);
                    if ($tile === null || ! is_string($row->result) || ! is_string($row->result_sha256)
                        || ! hash_equals($row->result_sha256, hash('sha256', $row->result))) {
                        throw new InvalidArgumentException('Computed depth tile checksum mismatch.');
                    }
                    $this->importer->import(explode("\n", $row->result), $row->result_sha256, scope: $tile, waterbody: $row->waterbody_id);
                    $this->db->update(<<<'SQL'
                        UPDATE depth_tile_requests SET status = 'done', result = NULL, error = NULL
                        WHERE waterbody_id = ? AND tile_key = ?
                        SQL, $identity);
                } catch (InvalidArgumentException|JsonException) {
                    $this->db->update(<<<'SQL'
                        UPDATE depth_tile_requests SET status = 'failed', result = NULL, error = 'invalid_grid',
                            next_attempt_at = now() + CASE WHEN attempts >= 3 THEN interval '7 days' ELSE interval '1 hour' END
                        WHERE waterbody_id = ? AND tile_key = ?
                        SQL, $identity);
                    $this->log->warning('Computed public depth tile rejected', ['waterbody' => $row->waterbody_id]);
                }

                return true;
            });
            if (! $handled) {
                break;
            }
        }
    }
}
