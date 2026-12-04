<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

beforeEach(function (): void {
    $this->user = User::factory()->create(['email' => 'angler@example.com']);
    $this->headers = bearer($this->postJson('/api/v1/auth/login', [
        'email' => 'angler@example.com', 'password' => 'password', 'device' => device(),
    ])->json('data.access_token'));

    $this->pull = fn(int|string $cursor = 0, int $limit = 200) => $this->getJson("/api/v1/sync/pull?cursor={$cursor}&limit={$limit}", $this->headers);
    $this->push = fn(array ...$operations) => $this->postJson('/api/v1/sync/push', ['operations' => $operations], $this->headers);
    $this->op = fn(string $entity, ?int $baseVersion, array $data, ?string $opId = null, ?string $id = null): array => [
        'op_id' => $opId ?? (string) Str::uuid(),
        'entity' => $entity,
        'id' => $id ?? $this->user->id,
        'action' => 'upsert',
        'base_version' => $baseVersion,
        'data' => $data,
    ];
});

it('delivers the initial state on the first pull', function (): void {
    $response = ($this->pull)()->assertOk();

    $changes = collect($response->json('data.changes'))->keyBy('entity');

    expect($changes->keys()->sort()->values()->all())->toBe(['fishing_pressure_consent', 'preferences', 'profile'])
        ->and($changes['fishing_pressure_consent']['data'])->toBe(['enabled' => false])
        ->and($changes['profile']['id'])->toBe($this->user->id)
        ->and($changes['profile']['version'])->toBe(1)
        ->and($changes['profile']['deleted'])->toBeFalse()
        ->and($changes['preferences']['data']['units']['length'])->toBe('m')
        ->and($response->json('data.has_more'))->toBeFalse();

    // Nothing new after the returned cursor.
    ($this->pull)($response->json('data.cursor'))->assertJsonCount(0, 'data.changes');
});

it('pages through changes in order', function (): void {
    $first = ($this->pull)(0, 1)->assertJsonCount(1, 'data.changes')->assertJsonPath('data.has_more', true);
    $second = ($this->pull)($first->json('data.cursor'), 1)->assertJsonCount(1, 'data.changes')->assertJsonPath('data.has_more', true);
    $third = ($this->pull)($second->json('data.cursor'), 1)->assertJsonCount(1, 'data.changes')->assertJsonPath('data.has_more', false);
    expect($third->json('data.changes.0.entity'))->not->toBe($second->json('data.changes.0.entity'))
        ->and((int) $third->json('data.cursor'))->toBeGreaterThan((int) $second->json('data.cursor'));

    expect($second->json('data.changes.0.entity'))->not->toBe($first->json('data.changes.0.entity'))
        ->and((int) $second->json('data.cursor'))->toBeGreaterThan((int) $first->json('data.cursor'));
});

it('applies a change based on the current version and bumps the version', function (): void {
    ($this->pull)();

    ($this->push)(($this->op)('profile', 1, ['nickname' => 'Щука', 'fishing_methods' => ['spinning']]))
        ->assertOk()
        ->assertJsonPath('data.results.0.status', 'applied')
        ->assertJsonPath('data.results.0.version', 2)
        ->assertJsonPath('data.results.0.record.nickname', 'Щука');

    $this->getJson('/api/v1/profile', $this->headers)->assertJsonPath('data.nickname', 'Щука');
});

it('returns a conflict with the server state instead of overwriting newer data (AC-024)', function (): void {
    ($this->pull)();
    // Another device changed the profile through REST: version 1 -> 2.
    $this->patchJson('/api/v1/profile', ['nickname' => 'From tablet'], $this->headers)->assertOk();

    ($this->push)(($this->op)('profile', 1, ['nickname' => 'From phone']))
        ->assertJsonPath('data.results.0.status', 'conflict')
        ->assertJsonPath('data.results.0.code', 'sync_conflict')
        ->assertJsonPath('data.results.0.version', 2)
        ->assertJsonPath('data.results.0.record.nickname', 'From tablet');

    $this->getJson('/api/v1/profile', $this->headers)->assertJsonPath('data.nickname', 'From tablet');
});

it('is idempotent by op_id: a re-sent operation returns the stored result', function (): void {
    ($this->pull)();
    $op = ($this->op)('profile', 1, ['nickname' => 'Pike']);

    ($this->push)($op)->assertJsonPath('data.results.0.status', 'applied')->assertJsonPath('data.results.0.version', 2);
    // Network dropped, the device sends the same queued operation again.
    ($this->push)($op)->assertJsonPath('data.results.0.status', 'applied')->assertJsonPath('data.results.0.version', 2);

    $this->getJson('/api/v1/sync/pull?cursor=0', $this->headers)
        ->assertJsonFragment(['entity' => 'profile', 'version' => 2]);
    expect(DB::table('sync_operations')->count())->toBe(1);
});

it('applies operations independently within one push', function (): void {
    ($this->pull)();

    ($this->push)(
        ($this->op)('preferences', 1, ['units' => ['length' => 'ft']]),
        ($this->op)('profile', 1, ['nickname' => '<bad>']),
    )
        ->assertJsonPath('data.results.0.status', 'applied')
        ->assertJsonPath('data.results.0.record.units.length', 'ft')
        ->assertJsonPath('data.results.1.status', 'rejected')
        ->assertJsonPath('data.results.1.code', 'validation_failed')
        ->assertJsonStructure(['data' => ['results' => [1 => ['errors' => ['nickname']]]]]);
});

it('rejects changes to records of another account (AC-008)', function (): void {
    $other = User::factory()->create();

    ($this->push)(($this->op)('profile', 1, ['nickname' => 'Hacker'], id: $other->id))
        ->assertJsonPath('data.results.0.status', 'rejected')
        ->assertJsonPath('data.results.0.code', 'not_found');
});

it('does not allow deleting the profile', function (): void {
    ($this->push)([...($this->op)('profile', 1, []), 'action' => 'delete'])
        ->assertJsonPath('data.results.0.status', 'rejected')
        ->assertJsonPath('data.results.0.code', 'sync_delete_not_allowed');
});

it('delivers REST changes through pull', function (): void {
    $cursor = ($this->pull)()->json('data.cursor');

    $this->patchJson('/api/v1/profile', ['units' => ['pressure' => 'mmhg']], $this->headers);

    ($this->pull)($cursor)
        ->assertJsonCount(1, 'data.changes')
        ->assertJsonPath('data.changes.0.entity', 'preferences')
        ->assertJsonPath('data.changes.0.version', 2)
        ->assertJsonPath('data.changes.0.data.units.pressure', 'mmhg');
});

it('validates the push envelope', function (array $payload, string $field): void {
    $this->postJson('/api/v1/sync/push', $payload, $this->headers)
        ->assertStatus(422)
        ->assertJsonStructure(['errors' => [$field]]);
})->with([
    'no operations' => [['operations' => []], 'operations'],
    'unknown entity' => [['operations' => [['op_id' => (string) Str::uuid(), 'entity' => 'spaceship', 'id' => (string) Str::uuid(), 'action' => 'upsert']]], 'operations.0.entity'],
    'bad op id' => [['operations' => [['op_id' => 'nope', 'entity' => 'profile', 'id' => (string) Str::uuid(), 'action' => 'upsert']]], 'operations.0.op_id'],
    'unknown action' => [['operations' => [['op_id' => (string) Str::uuid(), 'entity' => 'profile', 'id' => (string) Str::uuid(), 'action' => 'merge']]], 'operations.0.action'],
]);

it('isolates sync data between accounts', function (): void {
    User::factory()->create(['email' => 'other@example.com']);
    $other = bearer($this->postJson('/api/v1/auth/login', ['email' => 'other@example.com', 'password' => 'password', 'device' => device()])->json('data.access_token'));

    $mine = collect(($this->pull)()->json('data.changes'))->pluck('id')->unique()->all();
    $theirs = collect($this->getJson('/api/v1/sync/pull?cursor=0', $other)->json('data.changes'))->pluck('id')->unique()->all();

    expect($mine)->toBe([$this->user->id])->and($theirs)->not->toContain($this->user->id);
});
