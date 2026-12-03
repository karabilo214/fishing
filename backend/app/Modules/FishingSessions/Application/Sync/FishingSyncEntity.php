<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application\Sync;

use App\Modules\FishingSessions\Application\FishingHistory;
use App\Shared\Contracts\Sync\PreservesJsonInput;
use App\Shared\Contracts\Sync\SyncChange;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncResult;

abstract readonly class FishingSyncEntity implements SyncEntity, PreservesJsonInput
{
    protected const string ENTITY = '';

    public function __construct(private FishingHistory $history) {}

    public function name(): string
    {
        return static::ENTITY;
    }

    /** @return list<SyncChange> */
    public function changes(string $userId, int $afterSeq, int $limit): array
    {
        return $this->history->changes($userId, static::ENTITY, $afterSeq, $limit);
    }

    public function apply(string $userId, SyncOperation $operation): SyncResult
    {
        return $this->history->apply($userId, static::ENTITY, $operation->id, $operation->baseVersion, $operation->data, $operation->action, $operation->dataJson);
    }
}
