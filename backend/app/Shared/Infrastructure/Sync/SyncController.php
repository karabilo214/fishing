<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Sync;

use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncChange;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Security\ActorKey;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;
use stdClass;

final readonly class SyncController
{
    public const int MAX_PUSH = 100;

    public const int MAX_PULL = 500;

    public function __construct(private SyncService $sync) {}

    /**
     * Push local changes.
     *
     * Each operation is applied independently and is idempotent by `op_id`: re-sending returns
     * the stored result. A `conflict` result carries the current server record; nothing is overwritten.
     */
    public function push(Request $request): JsonResponse
    {
        /** @var array{operations: list<array{op_id: string, entity: string, id: string, action: string, base_version?: int|null, data?: array<string, mixed>}>} $validated */
        $validated = $request->validate([
            'operations' => ['required', 'array', 'list', 'min:1', 'max:' . self::MAX_PUSH],
            'operations.*.op_id' => ['required', 'uuid', 'distinct'],
            'operations.*.entity' => ['required', 'string', Rule::in($this->sync->entityNames())],
            'operations.*.id' => ['required', 'uuid'],
            'operations.*.action' => ['required', Rule::enum(SyncAction::class)],
            'operations.*.base_version' => ['nullable', 'integer', 'min:1'],
            'operations.*.data' => ['array'],
        ]);

        // Keep container shape for private immutable snapshots. Associative
        // request arrays alone cannot distinguish {} from [] or numeric maps.
        $raw = json_decode($request->getContent(), false);
        $rawOperations = $raw instanceof stdClass && is_array($raw->operations ?? null) ? $raw->operations : [];
        $operations = array_map(static fn(array $op, int $index): SyncOperation => new SyncOperation(
            opId: strtolower($op['op_id']),
            entity: $op['entity'],
            id: strtolower($op['id']),
            action: SyncAction::from($op['action']),
            baseVersion: $op['base_version'] ?? null,
            data: $op['data'] ?? [],
            dataJson: isset($rawOperations[$index]) && $rawOperations[$index] instanceof stdClass && ($rawOperations[$index]->data ?? null) instanceof stdClass
                ? json_encode($rawOperations[$index]->data, JSON_THROW_ON_ERROR) : null,
        ), $validated['operations'], array_keys($validated['operations']));

        $results = $this->sync->push($this->userId($request), $operations);

        $out = [];
        foreach ($results as $opId => $result) {
            $out[] = ['op_id' => $opId, ...$result->toArray()];
        }

        return new JsonResponse(['data' => ['results' => $out]]);
    }

    /**
     * Pull server changes after the cursor.
     *
     * Start with cursor 0, store the returned cursor after applying the page, repeat while has_more.
     */
    public function pull(Request $request): JsonResponse
    {
        /** @var array{cursor?: string|null, limit?: string|null} $validated */
        $validated = $request->validate([
            'cursor' => ['nullable', 'integer', 'min:0'],
            'limit' => ['nullable', 'integer', 'min:1', 'max:' . self::MAX_PULL],
        ]);

        $page = $this->sync->pull(
            $this->userId($request),
            (int) ($validated['cursor'] ?? 0),
            (int) ($validated['limit'] ?? 200),
        );

        return new JsonResponse(['data' => [
            'changes' => array_map(static fn(SyncChange $c): array => $c->toArray(), $page['changes']),
            'cursor' => (string) $page['cursor'],
            'has_more' => $page['has_more'],
        ]]);
    }

    private function userId(Request $request): string
    {
        $user = $request->user();

        if (! $user instanceof Authenticatable) {
            throw new AuthenticationException();
        }

        return ActorKey::identifier($user);
    }
}
