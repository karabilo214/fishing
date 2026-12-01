<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\File;

/** @param array<string, mixed> $overrides */
function waterbodyLine(string $id, float $lon, float $lat, array $overrides = []): string
{
    $d = 0.005;

    return json_encode([
        'type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[$lon, $lat], [$lon + $d, $lat], [$lon + $d, $lat + $d], [$lon, $lat + $d], [$lon, $lat]]]],
        'properties' => [
            'source' => 'hydrolakes-v10', 'source_id' => $id, 'name' => null, 'country_code' => 'FI',
            'country_name' => 'Finland', 'kind' => 'lake', 'area_m2' => 150000.0, 'shore_length_m' => 1800.0,
            'volume_m3' => 300000.0, 'volume_status' => 'modelled', 'depth_avg_m' => 2.0,
            'depth_avg_status' => 'modelled', 'elevation_m' => 85.0, 'pour_point' => [$lon, $lat],
            ...$overrides,
        ],
    ], JSON_THROW_ON_ERROR);
}

it('imports idempotently with deterministic identities', function (): void {
    $importer = app(WaterbodyImporter::class);
    $lines = [waterbodyLine('1', 24.0, 61.0), waterbodyLine('2', 24.2, 61.0, ['name' => 'Kuivajärvi'])];

    expect($importer->import($lines))->toBe(['imported' => 2]);
    $importer->import([waterbodyLine('1', 24.0, 61.0, ['name' => 'Renamed'])]);

    expect(DB::table('waterbodies')->count())->toBe(2)
        ->and(DB::table('waterbodies')->where('id', WaterbodyId::for('hydrolakes-v10', '1'))->value('name'))->toBe('Renamed');
});

it('rejects inconsistent value statuses and unknown kinds', function (array $overrides): void {
    app(WaterbodyImporter::class)->import([waterbodyLine('1', 24.0, 61.0, $overrides)]);
})->with([
    'depth without status' => [['depth_avg_status' => null]],
    'status without depth' => [['depth_avg_m' => null]],
    'unknown status' => [['volume_status' => 'guessed']],
    'unknown kind' => [['kind' => 'sea']],
    'bad country' => [['country_code' => 'fin']],
])->throws(InvalidArgumentException::class);

it('finds the nearest waterbodies for guests with geodesic distance', function (): void {
    app(WaterbodyImporter::class)->import([
        waterbodyLine('near', 24.01, 61.0),
        waterbodyLine('far', 24.2, 61.0),
        waterbodyLine('outside', 26.0, 61.0),
    ]);

    $response = $this->getJson('/api/v1/waterbodies/nearby?lat=61.002&lon=24.0&radius_m=20000')->assertOk();

    $ids = array_column($response->json('data'), 'source');
    expect(array_column($ids, 'record'))->toBe(['near', 'far'])
        ->and($response->json('data.0.distance_m'))->toBeGreaterThan(400.0)->toBeLessThan(700.0)
        ->and($response->json('data.0.depth_avg'))->toEqual(['value_m' => 2.0, 'status' => 'modelled'])
        ->and($response->json('data.0.name'))->toBeNull()
        ->and($response->json('data.0.geometry'))->toBeNull();
});

it('returns a waterbody card with its outline', function (): void {
    app(WaterbodyImporter::class)->import([waterbodyLine('1', 24.0, 61.0, ['name' => 'Kuivajärvi'])]);
    $id = WaterbodyId::for('hydrolakes-v10', '1');

    $this->getJson("/api/v1/waterbodies/{$id}")->assertOk()
        ->assertJsonPath('data.name', 'Kuivajärvi')
        ->assertJsonPath('data.geometry.type', 'MultiPolygon')
        ->assertJsonPath('data.source.id', 'hydrolakes-v10');
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', 'missing'))->assertNotFound();
    $this->getJson('/api/v1/waterbodies/not-a-uuid')->assertNotFound();
});

it('validates the search radius', function (): void {
    $this->getJson('/api/v1/waterbodies/nearby?lat=61&lon=24&radius_m=100000')->assertStatus(422);
});

it('imports a pinned file and refuses a mismatching checksum', function (): void {
    $dir = storage_path('framework/testing/waterbodies-' . bin2hex(random_bytes(6)));
    File::makeDirectory($dir, 0755, true);
    $path = $dir . '/lakes.ndjson.gz';
    file_put_contents($path, gzencode(waterbodyLine('1', 24.0, 61.0) . "\n" . waterbodyLine('2', 24.1, 61.0) . "\n"));

    expect(Artisan::call('waterbodies:import', ['path' => $path, '--sha256' => str_repeat('0', 64)]))->toBe(1)
        ->and(Artisan::call('waterbodies:import', ['path' => $path, '--sha256' => hash_file('sha256', $path)]))->toBe(0)
        ->and(DB::table('waterbodies')->count())->toBe(2);
    File::deleteDirectory($dir);
});


it('finds river polygons without inventing lake depth or volume', function (): void {
    $line = waterbodyLine('w100', 27.72, 64.22, [
        'source' => 'osm-rivers', 'kind' => 'river', 'name' => 'Kajaaninjoki',
        'depth_avg_m' => null, 'depth_avg_status' => null,
        'volume_m3' => null, 'volume_status' => null,
    ]);
    app(WaterbodyImporter::class)->import([$line]);
    $id = WaterbodyId::for('osm-rivers', 'w100');
    $this->getJson('/api/v1/waterbodies/nearby?lat=64.222&lon=27.722')
        ->assertOk()->assertJsonPath('data.0.kind', 'river')
        ->assertJsonPath('data.0.name', 'Kajaaninjoki')
        ->assertJsonPath('data.0.depth_avg', null);
    $this->getJson('/api/v1/waterbodies/' . $id)->assertOk()
        ->assertJsonPath('data.geometry.type', 'MultiPolygon')
        ->assertJsonPath('data.volume', null);
    $this->getJson('/api/v1/waterbodies/' . $id . '/depths')->assertOk()
        ->assertJsonPath('data.mode', 'C');
});

it('refuses river centre lines instead of manufacturing a water polygon', function (): void {
    $feature = json_decode(waterbodyLine('line', 24, 61, ['kind' => 'river']), true, flags: JSON_THROW_ON_ERROR);
    $feature['geometry'] = ['type' => 'LineString', 'coordinates' => [[24, 61], [24.1, 61.1]]];
    app(WaterbodyImporter::class)->import([json_encode($feature, JSON_THROW_ON_ERROR)]);
})->throws(InvalidArgumentException::class);
