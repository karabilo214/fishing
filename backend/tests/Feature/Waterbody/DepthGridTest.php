<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\DepthGridImporter;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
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

it('reports no data for a waterbody without a grid and 404 for an unknown one', function (): void {
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', '456') . '/depth-grid')
        ->assertOk()->assertJsonPath('data.status', 'no_data')->assertJsonPath('data.tiles', []);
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
