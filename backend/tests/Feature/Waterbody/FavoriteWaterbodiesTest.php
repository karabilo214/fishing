<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Waterbody\Application\Sync\FavoriteWaterbodySyncEntity;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

function favoriteLake(string $id, ?string $name): string
{
    return json_encode([
        'type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[24.0, 61.0], [24.01, 61.0], [24.01, 61.01], [24.0, 61.01], [24.0, 61.0]]]],
        'properties' => [
            'source' => 'hydrolakes-v10', 'source_id' => $id, 'name' => $name, 'country_code' => 'FI', 'country_name' => 'Finland',
            'kind' => 'lake', 'area_m2' => 600000.0, 'shore_length_m' => 4000.0, 'volume_m3' => null, 'volume_status' => null,
            'depth_avg_m' => null, 'depth_avg_status' => null, 'elevation_m' => 90.0,
        ],
    ], JSON_THROW_ON_ERROR);
}

beforeEach(function (): void {
    app(WaterbodyImporter::class)->import([favoriteLake('fav-a', 'Kyyvesi'), favoriteLake('fav-b', null)]);
    $this->lake = WaterbodyId::for('hydrolakes-v10', 'fav-a');
    $this->user = User::factory()->create(['email' => 'angler@example.com']);
    $this->headers = bearer($this->postJson('/api/v1/auth/login', [
        'email' => 'angler@example.com', 'password' => 'password', 'device' => device(),
    ])->json('data.access_token'));
    $this->favorite = fn(string $id, mixed $favorite) => $this->postJson('/api/v1/sync/push', ['operations' => [[
        'op_id' => (string) Str::uuid(), 'entity' => 'favorite_waterbody', 'id' => $id,
        'action' => 'upsert', 'base_version' => null, 'data' => ['favorite' => $favorite],
    ]]], $this->headers);
    $this->changes = fn(int $cursor = 0) => collect($this->getJson("/api/v1/sync/pull?cursor={$cursor}", $this->headers)->json('data.changes'))
        ->where('entity', 'favorite_waterbody')->values();
});

it('adds a favourite and delivers it with the name and a point inside', function (): void {
    ($this->favorite)($this->lake, true)->assertOk()
        ->assertJsonPath('data.results.0.status', 'applied')
        ->assertJsonPath('data.results.0.record.favorite', true)
        ->assertJsonPath('data.results.0.record.name', 'Kyyvesi');

    $change = ($this->changes)()->sole();
    expect($change['id'])->toBe($this->lake)
        ->and($change['deleted'])->toBeFalse()
        ->and($change['data']['latitude'])->toBeGreaterThan(61.0)
        ->and($change['data']['added_at'])->toMatch('/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/');
});

it('keeps a removal as a tombstone for other devices', function (): void {
    ($this->favorite)($this->lake, true);
    $cursor = (int) $this->getJson('/api/v1/sync/pull?cursor=0', $this->headers)->json('data.cursor');

    ($this->favorite)($this->lake, false)->assertJsonPath('data.results.0.status', 'applied');

    $change = ($this->changes)($cursor)->sole();
    expect($change['deleted'])->toBeTrue()
        ->and($change['data'])->toBeNull()
        ->and($change['version'])->toBe(2);
});

it('never conflicts: the last change wins', function (): void {
    ($this->favorite)($this->lake, true);
    ($this->favorite)($this->lake, true)->assertJsonPath('data.results.0.status', 'applied');
    expect(DB::table('favorite_waterbodies')->count())->toBe(1);
});

it('rejects unknown waterbodies, bad data and runaway lists', function (): void {
    ($this->favorite)(WaterbodyId::for('hydrolakes-v10', 'missing'), true)
        ->assertJsonPath('data.results.0.status', 'rejected')->assertJsonPath('data.results.0.code', 'not_found');
    ($this->favorite)($this->lake, 'yes')
        ->assertJsonPath('data.results.0.status', 'rejected')->assertJsonPath('data.results.0.code', 'validation_failed');

    // A full list refuses one more, but re-adding one already there still works.
    app(WaterbodyImporter::class)->import(array_map(fn(int $i): string => favoriteLake("bulk-{$i}", null), range(1, FavoriteWaterbodySyncEntity::LIMIT)));
    DB::table('favorite_waterbodies')->insert(array_map(fn(int $i): array => [
        'user_id' => $this->user->id, 'waterbody_id' => WaterbodyId::for('hydrolakes-v10', "bulk-{$i}"), 'created_at' => now(), 'updated_at' => now(),
    ], range(1, FavoriteWaterbodySyncEntity::LIMIT)));
    ($this->favorite)($this->lake, true)->assertJsonPath('data.results.0.code', 'favorites_limit');
    ($this->favorite)(WaterbodyId::for('hydrolakes-v10', 'bulk-1'), true)->assertJsonPath('data.results.0.status', 'applied');
    ($this->favorite)(WaterbodyId::for('hydrolakes-v10', 'bulk-2'), false)->assertJsonPath('data.results.0.status', 'applied');
});

it('shows a user only their own favourites', function (): void {
    ($this->favorite)($this->lake, true);
    User::factory()->create(['email' => 'other@example.com']);
    $headers = bearer($this->postJson('/api/v1/auth/login', [
        'email' => 'other@example.com', 'password' => 'password', 'device' => device(),
    ])->json('data.access_token'));

    $changes = collect($this->getJson('/api/v1/sync/pull?cursor=0', $headers)->json('data.changes'))->where('entity', 'favorite_waterbody');
    expect($changes)->toBeEmpty();
});
