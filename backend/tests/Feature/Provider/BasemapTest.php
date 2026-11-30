<?php

declare(strict_types=1);

use Illuminate\Support\Facades\DB;

it('serves base map styles to guests with attribution and offline limits', function (): void {
    $this->getJson('/api/v1/map/basemaps')->assertOk()
        ->assertJsonPath('data.0.id', 'openfreemap-liberty')
        ->assertJsonPath('data.0.style_url', 'https://tiles.openfreemap.org/styles/liberty')
        ->assertJsonPath('data.0.attribution', '© OpenFreeMap © OpenMapTiles © OpenStreetMap contributors')
        ->assertJsonPath('data.0.offline', ['max_tiles' => 3000, 'max_bytes' => 52428800, 'max_parallel' => 4]);
});

it('orders base maps by priority and hides disabled or non-commercial ones', function (): void {
    $insert = static function (string $id, int $priority, array $overrides = []): void {
        DB::table('data_providers')->insert([
            'id' => $id, 'kind' => 'map', 'name' => $id, 'licence' => 'ODbL', 'attribution' => $id, 'commercial_use' => true,
            'cost_model' => 'free', 'priority' => $priority, 'enabled' => true, 'endpoint' => "https://{$id}.test/style.json",
            'created_at' => now(), 'updated_at' => now(), ...$overrides,
        ]);
        DB::table('provider_coverage')->insert(['provider_id' => $id]);
    };
    $insert('own-protomaps', 10);
    $insert('switched-off', 1, ['enabled' => false]);
    $insert('hobby-only', 1, ['commercial_use' => false]);

    $ids = array_column($this->getJson('/api/v1/map/basemaps')->assertOk()->json('data'), 'id');

    expect($ids)->toBe(['own-protomaps', 'openfreemap-liberty']);
    expect($this->getJson('/api/v1/map/basemaps')->json('data.0.offline'))->toBe(['max_tiles' => null, 'max_bytes' => null, 'max_parallel' => null]);
});
