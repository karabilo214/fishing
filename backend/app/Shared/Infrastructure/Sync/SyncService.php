<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Sync;

use App\Shared\Contracts\Sync\PreservesJsonInput;
use App\Shared\Contracts\Sync\SyncChange;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncResult;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Carbon\CarbonImmutable;
use Illuminate\Contracts\Container\Container;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Support\Facades\Crypt;
use stdClass;
use Throwable;
use UnexpectedValueException;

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
        // Entity readers may acquire owner/attachment locks in nested
        // transactions. Retain them through every entity read: releasing a
        // parent's lock early could let a writer insert its child after the
        // parent read and advance this page's cursor past the missed parent.
        return $this->db->transaction(function () use ($userId, $cursor, $limit): array {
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
        });
    }

    private function applyOnce(string $userId, SyncOperation $operation): SyncResult
    {
        $stored = $this->db->table('sync_operations')
            ->where('user_id', $userId)
            ->where('op_id', $operation->opId)
            ->lockForUpdate()
            ->value('result');

        if (is_string($stored)) {
            return $this->replay($userId, $operation->opId, $stored);
        }

        $entity = $this->entities()[$operation->entity] ?? null;
        if ($entity instanceof PreservesJsonInput && $operation->dataJson !== null) {
            /** @var array<string,mixed> $original */
            $original = json_decode($operation->dataJson, true, 512, JSON_THROW_ON_ERROR);
            // This opt-in does not bypass entity validation. It prevents HTTP
            // convenience middleware from rewriting immutable source strings.
            $operation = new SyncOperation(
                $operation->opId,
                $operation->entity,
                $operation->id,
                $operation->action,
                $operation->baseVersion,
                $original,
                $operation->dataJson,
            );
        }
        $result = $entity !== null
            ? $entity->apply($userId, $operation)
            : SyncResult::rejected('sync_unknown_entity');

        $this->db->table('sync_operations')->insert([
            'user_id' => $userId,
            'op_id' => $operation->opId,
            'entity' => $operation->entity,
            'record_id' => $operation->id,
            // The replay journal contains the same private history as the owning
            // module. Keep only an encrypted, account/operation-bound copy.
            'result' => json_encode([
                'storage_version' => 'encrypted-sync-result/v1',
                'ciphertext' => Crypt::encryptString(json_encode([
                    'user_id' => $userId,
                    'op_id' => $operation->opId,
                    'result' => $result->toArray(),
                ], JSON_THROW_ON_ERROR)),
            ], JSON_THROW_ON_ERROR),
            'created_at' => CarbonImmutable::now(),
        ]);

        return $result;
    }

    private function replay(string $userId, string $opId, string $stored): SyncResult
    {
        try {
            $decoded = json_decode($stored, false, flags: JSON_THROW_ON_ERROR);
            if (! $decoded instanceof stdClass) {
                throw new UnexpectedValueException();
            }
            if (property_exists($decoded, 'storage_version')) {
                if ($decoded->storage_version !== 'encrypted-sync-result/v1' || ! is_string($decoded->ciphertext ?? null)) {
                    throw new UnexpectedValueException();
                }
                $payload = json_decode(Crypt::decryptString($decoded->ciphertext), false, flags: JSON_THROW_ON_ERROR);
                if (! $payload instanceof stdClass || ($payload->user_id ?? null) !== $userId || ($payload->op_id ?? null) !== $opId || ! ($payload->result ?? null) instanceof stdClass) {
                    throw new UnexpectedValueException();
                }
                $decoded = $payload->result;
            }
            /** @var array<string,mixed> $result */
            $result = (array) $decoded;
            // Cast only the protocol envelope, preserving nested JSON objects
            // such as an empty provider-facts map through a replay.
            if (($result['record'] ?? null) instanceof stdClass) {
                $result['record'] = (array) $result['record'];
            }
            if (($result['errors'] ?? null) instanceof stdClass) {
                $result['errors'] = (array) $result['errors'];
            }
            return SyncResult::fromArray($result);
        } catch (Throwable) {
            // A damaged journal cannot authorise a second application. Do not
            // attach decoding errors or their private inputs to error reports.
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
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
