<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application\Sync;

use App\Modules\Waterbody\Application\WaterbodyQueries;
use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncChange;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncResult;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/**
 * A user's favourite waterbody (roadmap 2.3.6); the record id is the waterbody id.
 *
 * Membership is a set: the last change wins and there is nothing to merge, so pushes never
 * conflict. A removal is kept as a tombstone. Pull adds the waterbody's name and a point
 * inside it, so a new device can list favourites before opening them.
 */
final readonly class FavoriteWaterbodySyncEntity implements SyncEntity
{
    /** Enough for real use; stops a runaway client from filling the table. */
    public const int LIMIT = 200;

    public function __construct(private ConnectionInterface $db) {}

    public function name(): string
    {
        return 'favorite_waterbody';
    }

    public function changes(string $userId, int $afterSeq, int $limit): array
    {
        $changes = [];
        foreach ($this->db->select(
            self::SELECT . ' WHERE f.user_id = ? AND f.sync_seq > ? ORDER BY f.sync_seq LIMIT ?',
            [$userId, $afterSeq, $limit],
        ) as $row) {
            if ($row instanceof stdClass) {
                $changes[] = $this->change($row);
            }
        }

        return $changes;
    }

    public function apply(string $userId, SyncOperation $operation): SyncResult
    {
        $favorite = $operation->action === SyncAction::Upsert && ($operation->data['favorite'] ?? null) === true;
        if ($operation->action === SyncAction::Upsert && ! is_bool($operation->data['favorite'] ?? null)) {
            return SyncResult::rejected('validation_failed', ['favorite' => ['The favorite field must be true or false.']]);
        }
        if ($this->db->selectOne('SELECT 1 AS ok FROM waterbodies WHERE id = ?', [$operation->id]) === null) {
            return SyncResult::rejected('not_found');
        }
        if ($favorite) {
            $count = $this->db->selectOne(
                'SELECT count(*) AS n FROM favorite_waterbodies WHERE user_id = ? AND NOT deleted AND waterbody_id <> ?',
                [$userId, $operation->id],
            );
            if ($count instanceof stdClass && is_numeric($count->n) && (int) $count->n >= self::LIMIT) {
                return SyncResult::rejected('favorites_limit');
            }
        }
        $this->db->statement(
            'INSERT INTO favorite_waterbodies (user_id, waterbody_id, deleted, created_at, updated_at)
             VALUES (?, ?, ?, now(), now())
             ON CONFLICT (user_id, waterbody_id) DO UPDATE SET deleted = EXCLUDED.deleted, updated_at = now()',
            [$userId, $operation->id, ! $favorite],
        );
        $row = $this->db->selectOne(self::SELECT . ' WHERE f.user_id = ? AND f.waterbody_id = ?', [$userId, $operation->id]);
        if (! $row instanceof stdClass) {
            return SyncResult::rejected('not_found');
        }
        $change = $this->change($row);

        return SyncResult::applied($change->version, $change->data ?? ['favorite' => false]);
    }

    private const string SELECT = "SELECT f.waterbody_id, f.deleted, f.version, f.sync_seq,
            to_char(f.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"') AS added_at,
            COALESCE(w.name, n.name) AS name, ST_Y(w.centroid) AS latitude, ST_X(w.centroid) AS longitude
        FROM favorite_waterbodies f
        JOIN waterbodies w ON w.id = f.waterbody_id
        " . WaterbodyQueries::NAMES;

    private function change(stdClass $row): SyncChange
    {
        $deleted = $row->deleted === true;

        return new SyncChange(
            is_numeric($row->sync_seq) ? (int) $row->sync_seq : 0,
            $this->name(),
            is_string($row->waterbody_id) ? $row->waterbody_id : '',
            is_numeric($row->version) ? (int) $row->version : 1,
            $deleted,
            $deleted ? null : [
                'favorite' => true,
                'name' => is_string($row->name) ? $row->name : null,
                'latitude' => is_numeric($row->latitude) ? (float) $row->latitude : null,
                'longitude' => is_numeric($row->longitude) ? (float) $row->longitude : null,
                'added_at' => is_string($row->added_at) ? $row->added_at : null,
            ],
        );
    }
}
