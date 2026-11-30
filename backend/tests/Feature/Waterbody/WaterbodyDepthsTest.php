<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\BathymetryImporter;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\DepthMode;
use App\Modules\Waterbody\Domain\WaterbodyId;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\File;

/** A square HydroLAKES-like lake of 0.01° at (lon, lat). */
function depthLake(string $id, float $lon, float $lat, ?float $depth = 2.0, string $status = 'modelled', ?string $name = null): string
{
    $d = 0.01;

    return json_encode([
        'type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[$lon, $lat], [$lon + $d, $lat], [$lon + $d, $lat + $d], [$lon, $lat + $d], [$lon, $lat]]]],
        'properties' => [
            'source' => 'hydrolakes-v10', 'source_id' => $id, 'name' => $name, 'country_code' => 'FI', 'country_name' => 'Finland',
            'kind' => 'lake', 'area_m2' => 600000.0, 'shore_length_m' => 4000.0, 'volume_m3' => null, 'volume_status' => null,
            'depth_avg_m' => $depth, 'depth_avg_status' => $depth === null ? null : $status, 'elevation_m' => 90.0,
        ],
    ], JSON_THROW_ON_ERROR);
}

/** @param array<string, mixed> $overrides */
function depthHeader(array $overrides = []): string
{
    return json_encode(['dataset' => [
        'id' => 'syke-depth-areas', 'provider' => 'Finnish Environment Institute (SYKE)', 'title' => 'Syvyysalueet',
        'kind' => 'measured_depth_zones', 'mode' => 'A', 'licence' => 'CC BY 4.0', 'attribution' => 'Lähde: SYKE',
        'srid' => 4326, 'data_date' => '2016-09-13', 'scale' => '1:10000', 'quality' => 'echo_sounding',
        'vertical_reference' => "depth below the lake's reference water level", 'input_sha256' => str_repeat('a', 64),
        ...$overrides,
    ]], JSON_THROW_ON_ERROR);
}

function depthZone(string $id, float $lon, float $lat, float $min, float $max, ?string $lake = 'L1', ?string $name = null): string
{
    $d = 0.002;

    return json_encode([
        'type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[$lon, $lat], [$lon + $d, $lat], [$lon + $d, $lat + $d], [$lon, $lat + $d], [$lon, $lat]]]],
        'properties' => ['source_id' => $id, 'lake_ref' => $lake, 'survey_ref' => null, 'lake_name' => $name, 'depth_min_m' => $min, 'depth_max_m' => $max],
    ], JSON_THROW_ON_ERROR);
}

beforeEach(function (): void {
    app(WaterbodyImporter::class)->import([
        depthLake('surveyed', 24.0, 61.0),
        depthLake('reported', 24.1, 61.0, 7.5, 'reported'),
        depthLake('estimated', 24.2, 61.0),
        depthLake('unknown', 24.3, 61.0, null),
    ]);
});

it('links measured zones to their lake and serves them in mode A', function (): void {
    $result = app(BathymetryImporter::class)->import([
        depthHeader(),
        depthZone('1', 24.001, 61.001, 0.0, 1.5),
        depthZone('2', 24.004, 61.004, 3.0, 6.0),
        depthZone('3', 24.006, 61.001, 3.0, 6.0),
        // Near-shore zone outside the generalised outline: follows its lake.
        depthZone('4', 23.9985, 61.004, 0.0, 1.5),
        // A zone of no known waterbody stays unlinked.
        depthZone('5', 25.5, 61.0, 0.0, 1.5, null),
    ], str_repeat('b', 64));

    $id = WaterbodyId::for('hydrolakes-v10', 'surveyed');
    expect($result)->toBe(['dataset' => 'syke-depth-areas', 'zones' => 5, 'linked_zones' => 4, 'waterbodies' => 1])
        ->and(DB::table('waterbody_depth_layers')->where('waterbody_id', $id)->count())->toBe(2);

    $this->getJson("/api/v1/waterbodies/{$id}/depths")->assertOk()
        ->assertJsonPath('data.mode', 'A')
        ->assertJsonPath('data.not_for_navigation', true)
        ->assertJsonPath('data.deepest_zone', ['min_m' => 3, 'max_m' => 6])
        ->assertJsonPath('data.datasets.0.attribution', 'Lähde: SYKE')
        ->assertJsonPath('data.datasets.0.data_date', '2016-09-13')
        ->assertJsonCount(2, 'data.zones.features')
        ->assertJsonPath('data.zones.features.0.properties.depth_max_m', 1.5)
        ->assertJsonPath('data.zones.features.0.geometry.type', 'MultiPolygon')
        ->assertJsonPath('data.mean_depth', ['value_m' => 2, 'status' => 'modelled', 'source' => 'hydrolakes-v10']);
});

it('never invents depths without measurements (AC-003)', function (string $lake, string $mode, ?string $status): void {
    $response = $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', $lake) . '/depths')->assertOk()
        ->assertJsonPath('data.mode', $mode)
        ->assertJsonPath('data.zones.features', [])
        ->assertJsonPath('data.deepest_zone', null)
        ->assertJsonPath('data.datasets', []);
    expect($response->json('data.mean_depth.status'))->toBe($status);
})->with([
    'reported overall depth' => ['reported', 'B', 'reported'],
    'modelled estimate only' => ['estimated', 'C', 'modelled'],
    'nothing known' => ['unknown', 'C', null],
]);

it('replaces a dataset on re-import', function (): void {
    $importer = app(BathymetryImporter::class);
    $importer->import([depthHeader(), depthZone('1', 24.001, 61.001, 0.0, 1.5), depthZone('2', 24.004, 61.004, 3.0, 6.0)], str_repeat('b', 64));
    $importer->import([depthHeader(), depthZone('1', 24.001, 61.001, 0.0, 1.5)], str_repeat('c', 64));

    expect(DB::table('waterbody_depth_zones')->count())->toBe(1)
        ->and(DB::table('waterbody_depth_layers')->count())->toBe(1)
        ->and(DB::table('bathymetry_datasets')->value('file_sha256'))->toBe(str_repeat('c', 64));
});

it('transforms zones from the Finnish national grid', function (): void {
    // EPSG:3067 square around 24.005E 61.005N.
    $zone = json_encode([
        'type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[338030, 6767000], [338130, 6767000], [338130, 6767100], [338030, 6767100], [338030, 6767000]]]],
        'properties' => ['source_id' => '1', 'lake_ref' => null, 'survey_ref' => null, 'depth_min_m' => 0.0, 'depth_max_m' => 1.5],
    ], JSON_THROW_ON_ERROR);

    $result = app(BathymetryImporter::class)->import([depthHeader(['srid' => 3067]), $zone], str_repeat('b', 64));

    expect($result['linked_zones'])->toBe(1);
});

it('accepts only measured mode A datasets with known coordinate systems', function (array $overrides): void {
    app(BathymetryImporter::class)->import([depthHeader($overrides), depthZone('1', 24.001, 61.001, 0.0, 1.5)], str_repeat('b', 64));
})->with([
    'modelled estimate' => [['mode' => 'C']],
    'other kind' => [['kind' => 'modelled_bathymetry_raster']],
    'unknown CRS' => [['srid' => 3857]],
    'no attribution' => [['attribution' => '']],
    'bad date' => [['data_date' => '13.09.2016']],
])->throws(InvalidArgumentException::class);

it('rejects inverted depth ranges and empty files', function (): void {
    expect(fn() => app(BathymetryImporter::class)->import([depthHeader(), depthZone('1', 24.001, 61.001, 3.0, 1.5)], str_repeat('b', 64)))
        ->toThrow(InvalidArgumentException::class)
        ->and(fn() => app(BathymetryImporter::class)->import([depthHeader()], str_repeat('b', 64)))
        ->toThrow(InvalidArgumentException::class);
});

it('returns 404 for unknown waterbodies', function (): void {
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', 'missing') . '/depths')->assertNotFound();
    $this->getJson('/api/v1/waterbodies/not-a-uuid/depths')->assertNotFound();
});

it('imports a pinned file through the console', function (): void {
    $dir = storage_path('framework/testing/depths-' . bin2hex(random_bytes(6)));
    File::makeDirectory($dir, 0755, true);
    $path = $dir . '/zones.ndjson.gz';
    file_put_contents($path, gzencode(depthHeader() . "\n" . depthZone('1', 24.001, 61.001, 0.0, 1.5) . "\n"));

    expect(Artisan::call('bathymetry:import', ['path' => $path, '--sha256' => str_repeat('0', 64)]))->toBe(1)
        ->and(Artisan::call('bathymetry:import', ['path' => $path, '--sha256' => hash_file('sha256', $path)]))->toBe(0)
        ->and(DB::table('bathymetry_datasets')->value('file_sha256'))->toBe(hash_file('sha256', $path));
    File::deleteDirectory($dir);
});

it('determines the depth mode from measurements first', function (): void {
    expect(DepthMode::determine(true, null))->toBe(DepthMode::Detailed)
        ->and(DepthMode::determine(true, 'modelled'))->toBe(DepthMode::Detailed)
        ->and(DepthMode::determine(false, 'reported'))->toBe(DepthMode::General)
        ->and(DepthMode::determine(false, 'modelled'))->toBe(DepthMode::MapOnly)
        ->and(DepthMode::determine(false, null))->toBe(DepthMode::MapOnly);
});

it('names an unnamed waterbody after its surveyed lake', function (): void {
    app(BathymetryImporter::class)->import([
        depthHeader(),
        depthZone('1', 24.001, 61.001, 0.0, 1.5, 'L1', 'Kyyvesi'),
        depthZone('2', 24.004, 61.004, 3.0, 6.0, 'L1', 'Kyyvesi'),
    ], str_repeat('b', 64));
    $id = WaterbodyId::for('hydrolakes-v10', 'surveyed');

    $this->getJson('/api/v1/waterbodies/nearby?lat=61.005&lon=24.005&radius_m=100&limit=1')->assertOk()
        ->assertJsonPath('data.0.id', $id)
        ->assertJsonPath('data.0.name', 'Kyyvesi')
        ->assertJsonPath('data.0.name_source', 'syke-depth-areas');
    $this->getJson("/api/v1/waterbodies/{$id}")->assertOk()->assertJsonPath('data.name', 'Kyyvesi');
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', 'reported'))->assertOk()
        ->assertJsonPath('data.name', null)
        ->assertJsonPath('data.name_source', null);
});

it('keeps the outline source name and never names merged or river surveys', function (): void {
    app(WaterbodyImporter::class)->import([depthLake('named', 24.4, 61.0, name: 'Pyhajarvi')]);
    app(BathymetryImporter::class)->import([
        depthHeader(),
        depthZone('1', 24.401, 61.001, 0.0, 1.5, 'L2', 'Pyhäjärvi'),
        // Two surveyed lakes in one outline: neither name is right for it.
        depthZone('2', 24.001, 61.001, 0.0, 1.5, 'L1', 'Kyyvesi'),
        depthZone('3', 24.004, 61.004, 0.0, 1.5, 'L3', 'Kulovesi'),
        // River sections carry no lake reference.
        depthZone('4', 24.201, 61.001, 0.0, 1.5, null, 'Puujoki'),
    ], str_repeat('b', 64));

    $name = fn(string $lake): ?string => $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', $lake))->json('data.name');
    expect($name('named'))->toBe('Pyhajarvi')
        ->and($this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', 'named'))->json('data.name_source'))->toBe('hydrolakes-v10')
        ->and($name('surveyed'))->toBeNull()
        ->and($name('estimated'))->toBeNull();
});

it('drops names a re-import no longer supports', function (): void {
    $importer = app(BathymetryImporter::class);
    $importer->import([depthHeader(), depthZone('1', 24.001, 61.001, 0.0, 1.5, 'L1', 'Kyyvesi')], str_repeat('b', 64));
    $importer->import([depthHeader(), depthZone('1', 24.001, 61.001, 0.0, 1.5)], str_repeat('c', 64));

    expect(DB::table('waterbody_names')->count())->toBe(0);
});
