<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\DepthGridImporter;
use App\Modules\Waterbody\Application\DepthGridRequests;
use App\Modules\Waterbody\Application\RasterBathymetryImporter;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;

/** @param array<string, mixed> $overrides */
function gridHeader(array $overrides = []): string
{
    return json_encode(['dataset' => [
        'id' => 'fused-nearshore-v1', 'kind' => 'fused_depth_grid', 'srid' => 4326,
        'algorithm_version' => 'test-1', 'parameters_sha256' => str_repeat('a', 64), 'input_sha256' => str_repeat('b', 64),
        'attribution' => 'Contains modified Copernicus Sentinel data 2024; NASA ICESat-2', 'licence' => 'mixed, see sources',
        'built_at' => '2026-12-03T10:00:00Z',
        ...$overrides,
    ]], JSON_THROW_ON_ERROR);
}

/** @param array<string, mixed> $overrides */
function gridTile(string $id = '123', int $part = 0, array $overrides = []): string
{
    $fixture = json_decode((string) file_get_contents(base_path('tests/Fixtures/bathymetry/depth-grid.json')), true, 512, JSON_THROW_ON_ERROR);

    return json_encode([
        'waterbody' => ['source' => 'hydrolakes-v10', 'source_id' => $id], 'part' => $part,
        'geotiff' => $fixture['geotiff'], 'sha256' => hash('sha256', (string) base64_decode($fixture['geotiff'], true)),
        'image_dates' => ['2024-05-12', '2024-09-20'], 'sources' => ['s2' => 0.6, 'measured' => 0.2],
        'processing' => ['calibration' => 's2_local', 'limit_m' => 4.0],
        ...$overrides,
    ], JSON_THROW_ON_ERROR);
}

/** @return list<int> */
function u16(string $base64): array
{
    return array_values(unpack('v*', (string) gzuncompress((string) base64_decode($base64, true))) ?: []);
}

beforeEach(function (): void {
    app(WaterbodyImporter::class)->import([depthLake('123', 24, 61), depthLake('456', 25, 61)]);
});

it('imports a fused grid and serves depth ranges without per-cell sources', function (): void {
    $result = app(DepthGridImporter::class)->import([gridHeader(), gridTile()], str_repeat('c', 64));
    expect($result)->toBe(['build' => 'fused-nearshore-v1', 'waterbodies' => 1, 'tiles' => 1]);

    $response = $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', '123') . '/depth-grid')
        ->assertOk()
        ->assertJsonPath('data.status', 'available')
        ->assertJsonPath('data.not_for_navigation', true)
        ->assertJsonPath('data.latest_image_date', '2024-09-20')
        ->assertJsonPath('data.attribution', 'Contains modified Copernicus Sentinel data 2024; NASA ICESat-2')
        ->assertJsonPath('data.tiles.0.width', 3)
        ->assertJsonPath('data.tiles.0.height', 2);
    $tile = $response->json('data.tiles.0');
    // Row-major from the north-west corner; 65535 = no data, 65534 = deeper than the minimum.
    expect(u16($tile['depth_min_cm']))->toBe([50, 100, 400, 65535, 200, 0])
        ->and(u16($tile['depth_max_cm']))->toBe([100, 150, 65534, 65535, 300, 50])
        ->and(array_values(unpack('C*', (string) gzuncompress((string) base64_decode($tile['quality'], true))) ?: []))->toBe([80, 70, 60, 0, 50, 90])
        ->and((float) $tile['origin_lon'])->toEqualWithDelta(24.001, 1e-9)
        ->and((float) $tile['cell_lat'])->toEqualWithDelta(0.0001, 1e-12);
    // The provenance band stays on the server.
    expect(json_encode($response->json(), JSON_THROW_ON_ERROR))->not->toContain('provenance')->not->toContain('s2_local');
});

it('reports an uncomputed waterbody and 404 for an unknown one', function (): void {
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', '456') . '/depth-grid')
        ->assertOk()->assertJsonPath('data.status', 'not_computed')->assertJsonPath('data.tiles', []);
    $this->getJson('/api/v1/waterbodies/00000000-0000-4000-8000-000000000000/depth-grid')->assertNotFound();
    $this->getJson('/api/v1/waterbodies/not-a-uuid/depth-grid')->assertNotFound();
});

it('does not serve grids when the provider is disabled in the registry', function (): void {
    app(DepthGridImporter::class)->import([gridHeader(), gridTile()], str_repeat('c', 64));
    DB::table('data_providers')->where('id', 'fused-nearshore-v1')->update(['enabled' => false]);
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', '123') . '/depth-grid')
        ->assertOk()->assertJsonPath('data.status', 'provider_disabled')->assertJsonPath('data.tiles', []);
});

it('replaces a rebuilt waterbody atomically and keeps others', function (): void {
    $importer = app(DepthGridImporter::class);
    $importer->import([gridHeader(), gridTile('123', 0), gridTile('123', 1)], str_repeat('c', 64));
    expect(DB::table('waterbody_depth_grids')->count())->toBe(2);
    $importer->import([gridHeader(['id' => 'fused-nearshore-v1-2026-12']), gridTile('123', 0)], str_repeat('d', 64));
    expect(DB::table('waterbody_depth_grids')->count())->toBe(1)
        ->and(DB::table('waterbody_depth_grids')->value('build_id'))->toBe('fused-nearshore-v1-2026-12');
});

it('rolls back the whole file on any invalid tile', function (array $lines): void {
    $importer = app(DepthGridImporter::class);
    $importer->import([gridHeader(), gridTile()], str_repeat('c', 64));
    expect(fn() => $importer->import($lines, str_repeat('e', 64)))->toThrow(InvalidArgumentException::class);
    expect(DB::table('waterbody_depth_grids')->count())->toBe(1)
        ->and(DB::table('depth_grid_builds')->value('file_sha256'))->toBe(str_repeat('c', 64));
})->with([
    'duplicate tile' => [fn() => [gridHeader(), gridTile(), gridTile()]],
    'unknown waterbody' => [fn() => [gridHeader(), gridTile('999')]],
    'modified bytes' => [fn() => [gridHeader(), gridTile('123', 0, ['sha256' => str_repeat('0', 64)])]],
    'unknown source' => [fn() => [gridHeader(), gridTile('123', 0, ['waterbody' => ['source' => 'osm', 'source_id' => '123']])]],
    'bad date' => [fn() => [gridHeader(), gridTile('123', 0, ['image_dates' => ['12.05.2024']])]],
    'misplaced tile' => [fn() => [gridHeader(), gridTile('456')]],
]);

it('refuses incomplete build provenance', function (array $override): void {
    app(DepthGridImporter::class)->import([gridHeader($override), gridTile()], str_repeat('c', 64));
})->with([
    [['kind' => 'measured_depth_zones']], [['srid' => 3067]], [['id' => 'globathy-v1']],
    [['attribution' => '']], [['parameters_sha256' => 'x']], [['built_at' => 'never']],
])->throws(InvalidArgumentException::class);

it('exports full geometries with source keys for the grid builder', function (): void {
    $path = sys_get_temp_dir() . '/geometries-' . bin2hex(random_bytes(4)) . '.ndjson';
    $this->artisan('waterbodies:export-geometries', ['output' => $path, '--bbox' => '23.9,60.9,24.1,61.1'])->assertSuccessful();
    $lines = array_values(array_filter(explode("\n", (string) file_get_contents($path))));
    unlink($path);
    expect($lines)->toHaveCount(1);
    $row = json_decode($lines[0], true, 64, JSON_THROW_ON_ERROR);
    expect($row['source'])->toBe('hydrolakes-v10')->and($row['source_id'])->toBe('123')
        ->and($row['kind'])->toBe('lake')->and($row['geometry']['type'])->toBeIn(['Polygon', 'MultiPolygon']);
});

function computedResult(string $id = '123'): string
{
    return gridHeader(['id' => 'fused-nearshore-v1-' . str_replace('-', '', WaterbodyId::for('hydrolakes-v10', $id))]) . "\n"
        . gridTile($id, overrides: ['processing' => ['relief_version' => 1, 'relief_features' => []]]) . "\n";
}

it('keeps a legacy grid available while requeuing it and publishes relief with its replacement', function (): void {
    $id = WaterbodyId::for('hydrolakes-v10', '123');
    $url = "/api/v1/waterbodies/{$id}/depth-grid";
    $importer = app(DepthGridImporter::class);
    $importer->import([gridHeader(), gridTile()], str_repeat('a', 64));
    DB::table('depth_grid_requests')->insert(['waterbody_id' => $id, 'status' => 'done', 'requested_at' => now(), 'finished_at' => now()]);
    $this->getJson($url)->assertOk()->assertJsonPath('data.relief_current', false)->assertJsonPath('data.profile_relief', null);
    $this->postJson("{$url}/request")->assertStatus(202)->assertJsonPath('data.status', 'pending');
    $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'available');

    $relief = [
        'type' => 'Feature', 'geometry' => ['type' => 'Point', 'coordinates' => [24.001, 61.001]],
        'properties' => ['kind' => 'slope_break_candidate', 'internal' => 'discard'],
    ];
    $result = gridHeader() . "\n" . gridTile(overrides: ['processing' => ['relief_version' => 1, 'relief_features' => [$relief]]]) . "\n";
    DB::table('depth_grid_requests')->where('waterbody_id', $id)->update([
        'status' => 'computed', 'result' => $result, 'result_sha256' => hash('sha256', $result), 'finished_at' => now(),
    ]);
    expect(app(DepthGridRequests::class)->importComputed())->toBe(['imported' => 1, 'failed' => 0]);
    $this->getJson($url)->assertOk()->assertJsonPath('data.relief_current', true)
        ->assertJsonPath('data.profile_relief.features.0.properties', ['kind' => 'slope_break_candidate']);
    $this->postJson("{$url}/request")->assertStatus(202)->assertJsonPath('data.status', 'available');
});

it('queues an uncomputed waterbody once and reports it as pending', function (): void {
    $id = WaterbodyId::for('hydrolakes-v10', '123');
    $this->getJson("/api/v1/waterbodies/{$id}/depth-grid")->assertOk()->assertJsonPath('data.status', 'not_computed');
    $this->postJson("/api/v1/waterbodies/{$id}/depth-grid/request")->assertStatus(202)->assertJsonPath('data.status', 'pending');
    $this->postJson("/api/v1/waterbodies/{$id}/depth-grid/request")->assertStatus(202)->assertJsonPath('data.status', 'pending');
    expect(DB::table('depth_grid_requests')->count())->toBe(1)
        ->and(DB::table('depth_grid_requests')->value('status'))->toBe('queued');
    $this->getJson("/api/v1/waterbodies/{$id}/depth-grid")->assertOk()->assertJsonPath('data.status', 'pending');
    $this->postJson('/api/v1/waterbodies/00000000-0000-4000-8000-000000000000/depth-grid/request')->assertNotFound();
});

it('imports what the worker computed and serves it', function (): void {
    $id = WaterbodyId::for('hydrolakes-v10', '123');
    app(DepthGridRequests::class)->request($id, 'test:fixture');
    $result = computedResult();
    DB::table('depth_grid_requests')->where('waterbody_id', $id)->update([
        'status' => 'computed', 'result' => $result, 'result_sha256' => hash('sha256', $result), 'finished_at' => now(),
    ]);
    expect(app(DepthGridRequests::class)->importComputed())->toBe(['imported' => 1, 'failed' => 0]);
    expect(DB::table('depth_grid_requests')->where('waterbody_id', $id)->first())
        ->status->toBe('done')->result->toBeNull();
    $this->getJson("/api/v1/waterbodies/{$id}/depth-grid")->assertOk()->assertJsonPath('data.status', 'available');
    // A fresh grid is not recomputed on every request.
    $this->postJson("/api/v1/waterbodies/{$id}/depth-grid/request")->assertStatus(202)->assertJsonPath('data.status', 'available');
    expect(DB::table('depth_grid_requests')->value('status'))->toBe('done');
});

it('keeps an invalid worker result out of the product and retries later', function (): void {
    $id = WaterbodyId::for('hydrolakes-v10', '123');
    app(DepthGridRequests::class)->request($id, 'test:fixture');
    $result = computedResult('456'); // a tile placed on another waterbody
    DB::table('depth_grid_requests')->where('waterbody_id', $id)->update([
        'status' => 'computed', 'result' => $result, 'result_sha256' => hash('sha256', $result), 'finished_at' => now(),
    ]);
    expect(app(DepthGridRequests::class)->importComputed())->toBe(['imported' => 0, 'failed' => 1]);
    $row = DB::table('depth_grid_requests')->where('waterbody_id', $id)->first();
    expect($row->status)->toBe('failed')->and($row->result)->toBeNull()->and($row->next_attempt_at)->not->toBeNull()
        ->and(DB::table('waterbody_depth_grids')->count())->toBe(0);
    // Before the retry time a new request does not requeue it.
    $this->postJson("/api/v1/waterbodies/{$id}/depth-grid/request")->assertStatus(202)->assertJsonPath('data.status', 'pending');
    expect(DB::table('depth_grid_requests')->value('status'))->toBe('failed');
    DB::table('depth_grid_requests')->update(['next_attempt_at' => now()->subMinute()]);
    $this->postJson("/api/v1/waterbodies/{$id}/depth-grid/request")->assertStatus(202);
    expect(DB::table('depth_grid_requests')->value('status'))->toBe('queued');
});

it('reports unavailable when the worker found no depths, and recomputes only after a season', function (): void {
    $id = WaterbodyId::for('hydrolakes-v10', '123');
    DB::table('depth_grid_requests')->insert(['waterbody_id' => $id, 'status' => 'unavailable', 'requested_at' => now(), 'finished_at' => now()]);
    $this->getJson("/api/v1/waterbodies/{$id}/depth-grid")->assertOk()->assertJsonPath('data.status', 'unavailable');
    $this->postJson("/api/v1/waterbodies/{$id}/depth-grid/request")->assertStatus(202)->assertJsonPath('data.status', 'unavailable');
    DB::table('depth_grid_requests')->update(['finished_at' => now()->subDays(DepthGridRequests::RECOMPUTE_AFTER_DAYS + 1)]);
    $this->postJson("/api/v1/waterbodies/{$id}/depth-grid/request")->assertStatus(202)->assertJsonPath('data.status', 'pending');
});

it('does not start computations while the provider is disabled', function (): void {
    DB::table('data_providers')->where('id', 'fused-nearshore-v1')->update(['enabled' => false]);
    $this->postJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', '123') . '/depth-grid/request')
        ->assertStatus(202)->assertJsonPath('data.status', 'provider_disabled');
    expect(DB::table('depth_grid_requests')->count())->toBe(0);
});

it('queues public cells idempotently and publishes only the completed cell without replacing legacy grids', function (): void {
    $id = WaterbodyId::for('hydrolakes-v10', '123');
    $path = "/api/v1/waterbodies/{$id}/depth-grid/tiles";
    $tile = '15100.9888';
    $outside = '15200.9888';
    app(DepthGridImporter::class)->import([gridHeader(), gridTile()], str_repeat('a', 64));

    foreach (range(1, 2) as $_) {
        $this->postJson($path, ['tiles' => [$tile, $outside]])->assertOk()
            ->assertJsonPath('data.tiles.0.key', $tile)
            ->assertJsonPath('data.tiles.0.status', 'pending')
            ->assertJsonPath('data.tiles.0.grid.status', 'available')
            ->assertJsonPath('data.tiles.1.status', 'outside_waterbody')
            ->assertJsonPath('data.tiles.1.grid', null);
    }
    expect(DB::table('depth_tile_requests')->count())->toBe(1)
        ->and(DB::table('depth_grid_requests')->count())->toBe(0);
    $build = 'fused-nearshore-v1-tile-' . substr(hash('sha256', $id . '/' . $tile), 0, 32);
    $result = gridHeader(['id' => $build]) . "\n" . gridTile() . "\n";
    DB::table('depth_tile_requests')->where('tile_key', $tile)->update([
        'status' => 'computed', 'result' => $result, 'result_sha256' => hash('sha256', $result), 'finished_at' => now(),
    ]);
    app(App\Modules\Waterbody\Application\DepthTileRequests::class)->importComputed();
    expect(DB::table('waterbody_depth_grids')->whereNull('tile_key')->count())->toBe(1)
        ->and(DB::table('waterbody_depth_grids')->where('tile_key', $tile)->count())->toBe(1)
        ->and(DB::table('depth_tile_requests')->value('status'))->toBe('done');
    $this->postJson($path, ['tiles' => [$tile]])->assertOk()
        ->assertJsonPath('data.tiles.0.status', 'available')
        ->assertJsonPath('data.tiles.0.modelled', false);
    $this->postJson($path, ['tiles' => ['18000.0']])->assertUnprocessable();
    $this->postJson($path, ['tiles' => [$tile, $tile]])->assertUnprocessable();
    $this->postJson($path, ['tiles' => [$tile], 'latitude' => 61])->assertUnprocessable();
});

it('recovers a failed tile after its retry time without affecting another cell', function (): void {
    $id = WaterbodyId::for('hydrolakes-v10', '123');
    $tile = '15100.9888';
    $path = "/api/v1/waterbodies/{$id}/depth-grid/tiles";
    $this->postJson($path, ['tiles' => [$tile]])->assertOk()->assertJsonPath('data.tiles.0.status', 'pending');
    $result = gridHeader() . "\n" . gridTile() . "\n"; // A legacy build must not be imported as a public cell.
    DB::table('depth_tile_requests')->update([
        'status' => 'computed', 'result' => $result, 'result_sha256' => hash('sha256', $result), 'finished_at' => now(),
    ]);
    app(App\Modules\Waterbody\Application\DepthTileRequests::class)->importComputed();
    expect(DB::table('depth_tile_requests')->value('status'))->toBe('failed');
    $this->postJson($path, ['tiles' => [$tile]])->assertOk();
    expect(DB::table('depth_tile_requests')->value('status'))->toBe('failed');
    DB::table('depth_tile_requests')->update(['next_attempt_at' => now()->subMinute()]);
    $this->postJson($path, ['tiles' => [$tile]])->assertOk()->assertJsonPath('data.tiles.0.status', 'pending');
    expect(DB::table('depth_tile_requests')->value('status'))->toBe('queued')
        ->and(DB::table('waterbody_depth_grids')->count())->toBe(0);
});

it('limits new public calculations by initiator and server without charging replays or cached tiles', function (): void {
    config(['workloads.depth_daily_actor_limit' => 1, 'workloads.depth_daily_server_limit' => 2]);
    $lake = WaterbodyId::for('hydrolakes-v10', '123');
    $otherLake = WaterbodyId::for('hydrolakes-v10', '456');
    $legacy = "/api/v1/waterbodies/{$lake}/depth-grid/request";
    $otherLegacy = "/api/v1/waterbodies/{$otherLake}/depth-grid/request";
    $tiles = "/api/v1/waterbodies/{$lake}/depth-grid/tiles";
    $key = '15100.9888';

    $this->postJson($legacy)->assertStatus(202)->assertJsonPath('data.status', 'pending');
    $this->postJson($tiles, ['tiles' => [$key]])->assertOk()->assertJsonPath('data.tiles.0.status', 'quota_exhausted');

    App\Modules\Auth\Domain\Models\User::factory()->create(['email' => 'depth-test@example.invalid']);
    $bearer = bearer($this->postJson('/api/v1/auth/login', [
        'email' => 'depth-test@example.invalid', 'password' => 'password', 'device' => device(),
    ])->assertOk()->json('data.access_token'));
    Auth::forgetGuards();
    $this->postJson($legacy, headers: $bearer)->assertStatus(202)->assertJsonPath('data.status', 'pending');
    $this->postJson($tiles, ['tiles' => [$key]], $bearer)->assertOk()->assertJsonPath('data.tiles.0.status', 'pending');
    Auth::forgetGuards();
    $this->withServerVariables(['REMOTE_ADDR' => '192.0.2.12'])->postJson($otherLegacy)
        ->assertStatus(202)->assertJsonPath('data.status', 'quota_exhausted');

    $result = gridHeader(['id' => 'fused-nearshore-v1-tile-' . substr(hash('sha256', $lake . '/' . $key), 0, 32)]) . "\n" . gridTile() . "\n";
    DB::table('depth_tile_requests')->update(['status' => 'computed', 'result' => $result, 'result_sha256' => hash('sha256', $result), 'finished_at' => now()]);
    app(App\Modules\Waterbody\Application\DepthTileRequests::class)->importComputed();
    $this->postJson($tiles, ['tiles' => [$key]])->assertOk()->assertJsonPath('data.tiles.0.status', 'available');

    expect((int) DB::table('depth_daily_admissions')->sum('admitted'))->toBe(2)
        ->and(DB::table('depth_daily_admissions')->pluck('actor_hash')->all())->each->toMatch('/^[0-9a-f]{64}$/');
    $this->travel(1)->days();
    $this->postJson($otherLegacy)->assertStatus(202)->assertJsonPath('data.status', 'pending');
    expect(DB::table('depth_daily_admissions')->distinct()->count('day'))->toBe(2);
});

it('returns existing public depths during a satellite outage and reports aggregate workload health', function (): void {
    $id = WaterbodyId::for('hydrolakes-v10', '123');
    app(RasterBathymetryImporter::class)->import([rasterHeader(), modelRaster()], str_repeat('b', 64));
    DB::table('depth_provider_circuit')->insert([
        'provider' => 'sentinel', 'failures' => 5, 'first_failure_at' => now(), 'open_until' => now()->addHour(),
    ]);
    $this->postJson("/api/v1/waterbodies/{$id}/depth-grid/tiles", ['tiles' => ['15100.9888']])
        ->assertOk()->assertJsonPath('data.tiles.0.status', 'busy')
        ->assertJsonPath('data.tiles.0.grid.status', 'available')->assertJsonPath('data.tiles.0.modelled', true);
    expect(DB::table('depth_tile_requests')->count())->toBe(0);
    $this->artisan('workloads:status')->assertSuccessful();
});
