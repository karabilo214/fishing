<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Sync;

/**
 * A synchronisable entity type (spec §24). Register implementations with the tag SyncEntity::TAG.
 *
 * Storage convention: the table has `version` and `sync_seq` columns maintained by the
 * `sync_touch` database trigger (see the sync migration), so every change — through sync or REST —
 * gets a new version and a new position in the global change sequence.
 */
interface SyncEntity
{
    public const string TAG = 'sync.entities';

    /**
     * Entity name in the sync protocol, e.g. "profile", "tackle", "catch".
     */
    public function name(): string;

    /**
     * Changes of the user's records with sync_seq > $afterSeq, ordered by sync_seq.
     *
     * @return list<SyncChange>
     */
    public function changes(string $userId, int $afterSeq, int $limit): array;

    /**
     * Applies a pushed change inside the caller's transaction. Conflict resolution is entity
     * specific; it must never overwrite newer server data silently.
     */
    public function apply(string $userId, SyncOperation $operation): SyncResult;
}
