<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Sync;

use App\Shared\Contracts\Sync\SyncChange;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncResult;
use Carbon\CarbonImmutable;
use Illuminate\Contracts\Container\Container;
use Illuminate\Database\ConnectionInterface;

final class SyncService
{
    /** @var array<string, SyncEntity>|null */
    private ?array $entities = null;

    public function __construct(
        private readonly Container $container,
        private readonly ConnectionInterface $db,
    ) {}

    /**
     * @return list<string>
     */
    public function entityNames(): array
    {
        return array_keys($this->entities());
    }

    /**
     * Applies pushed changes one by one; each is idempotent by its opId.
     *
     * @param  list<SyncOperation>  $operations
     * @return array<string, SyncResult> keyed by opId
     */
    public function push(string $userId, array $operations): array
    {
        $results = [];

        foreach ($operations as $operation) {
            $results[$operation->opId] = $this->db->transaction(fn(): SyncResult => $this->applyOnce($userId, $operation));
        }

        return $results;
    }

    /**
     * @return array{changes: list<SyncChange>, cursor: int, has_more: bool}
     */
    public function pull(string $userId, int $cursor, int $limit): array
    {
        $changes = [];

        // Each entity returns at most limit + 1 rows; merging by sequence keeps a single global order.
        foreach ($this->entities() as $entity) {
            array_push($changes, ...$entity->changes($userId, $cursor, $limit + 1));
        }

        usort($changes, static fn(SyncChange $a, SyncChange $b): int => $a->seq <=> $b->seq);

        $hasMore = count($changes) > $limit;
        $page = array_slice($changes, 0, $limit);
        $last = end($page);

        return [
            'changes' => $page,
            'cursor' => $last instanceof SyncChange ? $last->seq : $cursor,
            'has_more' => $hasMore,
        ];
    }

    private function applyOnce(string $userId, SyncOperation $operation): SyncResult
    {
        $stored = $this->db->table('sync_operations')
            ->where('user_id', $userId)
            ->where('op_id', $operation->opId)
            ->lockForUpdate()
            ->value('result');

        if (is_string($stored)) {
            /** @var array<string, mixed> $decoded */
            $decoded = json_decode($stored, true, flags: JSON_THROW_ON_ERROR);

            return SyncResult::fromArray($decoded);
        }

        $entity = $this->entities()[$operation->entity] ?? null;
        $result = $entity !== null
            ? $entity->apply($userId, $operation)
            : SyncResult::rejected('sync_unknown_entity');

        $this->db->table('sync_operations')->insert([
            'user_id' => $userId,
            'op_id' => $operation->opId,
            'entity' => $operation->entity,
            'record_id' => $operation->id,
            'result' => json_encode($result->toArray(), JSON_THROW_ON_ERROR),
            'created_at' => CarbonImmutable::now(),
        ]);

        return $result;
    }

    /**
     * @return array<string, SyncEntity>
     */
    private function entities(): array
    {
        if ($this->entities === null) {
            $this->entities = [];

            /** @var iterable<SyncEntity> $tagged */
            $tagged = $this->container->tagged(SyncEntity::TAG);

            foreach ($tagged as $entity) {
                $this->entities[$entity->name()] = $entity;
            }
        }

        return $this->entities;
    }
}
