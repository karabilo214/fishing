<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\RasterBathymetryImporter;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use Illuminate\Support\Facades\DB;

/** @param array<string, mixed> $overrides */
function rasterHeader(array $overrides = []): string
{
    return json_encode(['dataset' => [
        'id' => 'globathy-v1', 'provider' => 'GLOBathy', 'title' => 'GLOBathy v1',
        'kind' => 'modelled_bathymetry_raster', 'mode' => 'C', 'licence' => 'CC0 1.0',
        'attribution' => 'Khazaei et al. (2022)', 'srid' => 4326, 'quality' => 'modelled_not_surveyed',
        'vertical_reference' => 'modelled depth below water surface', 'input_sha256' => str_repeat('a', 64),
        ...$overrides,
    ]], JSON_THROW_ON_ERROR);
}

function modelRaster(string $id = '123'): string
{
    $raster = json_decode(file_get_contents(base_path('tests/Fixtures/bathymetry/model-raster.json')), true, 512, JSON_THROW_ON_ERROR);

    return json_encode(['source_id' => $id, 'geotiff' => $raster['geotiff'], 'sha256' => hash('sha256', base64_decode($raster['geotiff'], true))], JSON_THROW_ON_ERROR);
}

beforeEach(function (): void {
    app(WaterbodyImporter::class)->import([depthLake('123', 24, 61)]);
});

it('stores original model pixels including nodata without changing measured depth mode', function (): void {
    $result = app(RasterBathymetryImporter::class)->import([rasterHeader(), modelRaster()], str_repeat('b', 64));
    expect($result)->toBe(['dataset' => 'globathy-v1', 'waterbodies' => 1, 'tiles' => 1]);
    $row = DB::selectOne('SELECT ST_Value(rast, 1, 1) AS first, ST_Value(rast, 1, 2) AS missing, ST_Value(rast, 2, 2) AS zero FROM waterbody_bathymetry_rasters');
    expect((float) $row->first)->toBe(2.5)->and($row->missing)->toBeNull()->and((float) $row->zero)->toBe(0.0);
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', '123') . '/depths')
        ->assertOk()->assertJsonPath('data.mode', 'C')->assertJsonPath('data.zones.features', []);
});

it('replaces rasters atomically and rejects duplicate and unknown source ids', function (): void {
    $importer = app(RasterBathymetryImporter::class);
    $importer->import([rasterHeader(), modelRaster()], str_repeat('b', 64));
    foreach ([[rasterHeader(), modelRaster(), modelRaster()], [rasterHeader(), modelRaster('999')]] as $lines) {
        expect(fn() => $importer->import($lines, str_repeat('c', 64)))->toThrow(InvalidArgumentException::class);
        expect(DB::table('waterbody_bathymetry_rasters')->count())->toBe(1)
            ->and(DB::table('bathymetry_datasets')->value('file_sha256'))->toBe(str_repeat('b', 64));
    }
    $importer->import([rasterHeader(), modelRaster()], str_repeat('d', 64));
    expect(DB::table('waterbody_bathymetry_rasters')->count())->toBe(1);
});

it('refuses measured labels and incomplete provenance for model rasters', function (array $override): void {
    app(RasterBathymetryImporter::class)->import([rasterHeader($override), modelRaster()], str_repeat('b', 64));
})->with([
    [['mode' => 'A']], [['kind' => 'measured_depth_zones']], [['srid' => 3067]],
    [['licence' => 'unknown']], [['input_sha256' => 'missing']], [['attribution' => '']],
])->throws(InvalidArgumentException::class);

it('rejects modified original raster bytes before touching the stored data', function (): void {
    $row = json_decode(modelRaster(), true, 512, JSON_THROW_ON_ERROR);
    $row['sha256'] = str_repeat('0', 64);
    expect(fn() => app(RasterBathymetryImporter::class)->import([rasterHeader(), json_encode($row, JSON_THROW_ON_ERROR)], str_repeat('b', 64)))
        ->toThrow(InvalidArgumentException::class);
    expect(DB::table('bathymetry_datasets')->count())->toBe(0);
});

it('samples the original model cell publicly with an explicit restriction on precision', function (): void {
    app(RasterBathymetryImporter::class)->import([rasterHeader(), modelRaster()], str_repeat('b', 64));
    $path = '/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', '123') . '/model-depth';
    $this->getJson($path . '?lat=61.0019&lon=24.0011')->assertOk()
        ->assertJsonPath('data.status', 'modelled')->assertJsonPath('data.depth_m', 2.5)
        ->assertJsonPath('data.suitable_for_precise_cast', false)->assertJsonPath('data.not_for_navigation', true)
        ->assertJsonPath('data.licence', 'CC0 1.0')->assertJsonPath('data.dataset', 'globathy-v1');
    // Nodata is unknown, whereas a zero cell really is zero in the source.
    $this->getJson($path . '?lat=61.0016&lon=24.0011')->assertOk()->assertJsonPath('data.status', 'no_data')->assertJsonPath('data.depth_m', null);
    $this->getJson($path . '?lat=61.0016&lon=24.0014')->assertOk()->assertJsonPath('data.depth_m', 0);
    // Do not sample outside the source lake, even if a raster's bounding box extends there.
    $this->getJson($path . '?lat=60&lon=24')->assertOk()->assertJsonPath('data.status', 'outside_waterbody')->assertJsonPath('data.depth_m', null);
    $this->getJson($path . '?lat=91&lon=24')->assertUnprocessable();
    $this->getJson($path)->assertUnprocessable();
    $this->getJson('/api/v1/waterbodies/invalid/model-depth?lat=61&lon=24')->assertNotFound();
});

it('honours the provider switch for locally imported model data', function (): void {
    app(RasterBathymetryImporter::class)->import([rasterHeader(), modelRaster()], str_repeat('b', 64));
    DB::table('data_providers')->where('id', 'globathy-v1')->update(['enabled' => false]);
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', '123') . '/model-depth?lat=61.0019&lon=24.0011')
        ->assertOk()->assertJsonPath('data.status', 'provider_disabled')->assertJsonPath('data.depth_m', null);
    expect(DB::table('waterbody_bathymetry_rasters')->count())->toBe(1);
});

it('imports many model grids with a bounded number of database round trips', function (): void {
    $lakes = [];
    $rasters = [rasterHeader()];
    for ($id = 2000; $id < 2050; $id++) {
        $lakes[] = depthLake((string) $id, 24, 61);
        $rasters[] = modelRaster((string) $id);
    }
    app(WaterbodyImporter::class)->import($lakes);
    DB::enableQueryLog();
    try {
        $result = app(RasterBathymetryImporter::class)->import($rasters, str_repeat('b', 64));
        $queries = count(DB::getQueryLog());
    } finally {
        DB::disableQueryLog();
        DB::flushQueryLog();
    }
    expect($result['waterbodies'])->toBe(50)->and($result['tiles'])->toBe(50)
        ->and($queries)->toBeLessThanOrEqual(15);
});

it('rolls back earlier raster batches when a later batch is invalid', function (): void {
    $importer = app(RasterBathymetryImporter::class);
    $importer->import([rasterHeader(), modelRaster()], str_repeat('b', 64));
    $lakes = [];
    $rasters = [rasterHeader()];
    for ($id = 4000; $id < 4100; $id++) {
        $lakes[] = depthLake((string) $id, 24, 61);
        $rasters[] = modelRaster((string) $id);
    }
    app(WaterbodyImporter::class)->import($lakes);
    $rasters[] = modelRaster('99999999');
    expect(fn() => $importer->import($rasters, str_repeat('c', 64)))->toThrow(InvalidArgumentException::class);
    expect(DB::table('waterbody_bathymetry_rasters')->count())->toBe(1)
        ->and(DB::table('waterbody_bathymetry_rasters')->value('source_id'))->toBe('123')
        ->and(DB::table('bathymetry_datasets')->value('file_sha256'))->toBe(str_repeat('b', 64));
});

it('appends a region without losing earlier model coverage and keeps both file pins', function (): void {
    app(WaterbodyImporter::class)->import([depthLake('456', 24, 61)]);
    $importer = app(RasterBathymetryImporter::class);
    $importer->import([rasterHeader(), modelRaster()], str_repeat('b', 64));
    $result = $importer->import([rasterHeader(), modelRaster('456')], str_repeat('c', 64), null, true);
    expect($result['waterbodies'])->toBe(2)->and($result['tiles'])->toBe(2)
        ->and(DB::table('bathymetry_raster_imports')->pluck('file_sha256')->sort()->values()->all())
        ->toBe([str_repeat('b', 64), str_repeat('c', 64)]);
    $importer->import([rasterHeader(), modelRaster('456')], str_repeat('c', 64), null, true);
    expect(DB::table('waterbody_bathymetry_rasters')->count())->toBe(2)
        ->and(DB::table('bathymetry_raster_imports')->count())->toBe(2);
});

it('refuses to append an incompatible source archive or to create an incomplete base implicitly', function (): void {
    $importer = app(RasterBathymetryImporter::class);
    expect(fn() => $importer->import([rasterHeader(), modelRaster()], str_repeat('b', 64), null, true))
        ->toThrow(InvalidArgumentException::class);
    $importer->import([rasterHeader(), modelRaster()], str_repeat('b', 64));
    expect(fn() => $importer->import([rasterHeader(['input_sha256' => str_repeat('d', 64)]), modelRaster()], str_repeat('c', 64), null, true))
        ->toThrow(InvalidArgumentException::class);
    expect(DB::table('waterbody_bathymetry_rasters')->count())->toBe(1)
        ->and(DB::table('bathymetry_datasets')->value('file_sha256'))->toBe(str_repeat('b', 64));
});

it('keeps earlier parts of a lake when its later raster part crosses a batch boundary', function (): void {
    $lakes = [];
    $rasters = [rasterHeader(), modelRaster()];
    for ($id = 5000; $id < 5099; $id++) {
        $lakes[] = depthLake((string) $id, 24, 61);
        $rasters[] = modelRaster((string) $id);
    }
    app(WaterbodyImporter::class)->import($lakes);
    $last = json_decode(modelRaster(), true, 512, JSON_THROW_ON_ERROR);
    $last['part'] = 1;
    $rasters[] = json_encode($last, JSON_THROW_ON_ERROR);
    $result = app(RasterBathymetryImporter::class)->import($rasters, str_repeat('b', 64));
    expect($result['tiles'])->toBe(101)
        ->and(DB::table('waterbody_bathymetry_rasters')->where('source_id', '123')->count())->toBe(2);
});

it('serves a model-only public tile while a fused job is queued and honours the source switch', function (): void {
    app(RasterBathymetryImporter::class)->import([rasterHeader(), modelRaster()], str_repeat('b', 64));
    $path = '/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', '123') . '/depth-grid/tiles';
    $response = $this->postJson($path, ['tiles' => ['15100.9888']])->assertOk()
        ->assertJsonPath('data.tiles.0.status', 'pending')
        ->assertJsonPath('data.tiles.0.modelled', true)
        ->assertJsonPath('data.tiles.0.grid.not_for_navigation', true)
        ->assertJsonPath('data.tiles.0.grid.attribution', 'Khazaei et al. (2022)');
    expect(u16($response->json('data.tiles.0.grid.tiles.0.depth_min_cm'))[0])->toBe(125)
        ->and(u16($response->json('data.tiles.0.grid.tiles.0.depth_max_cm'))[0])->toBe(375);
    DB::table('data_providers')->where('id', 'globathy-v1')->update(['enabled' => false]);
    $this->postJson($path, ['tiles' => ['15100.9888']])->assertOk()
        ->assertJsonPath('data.model_enabled', false)
        ->assertJsonPath('data.tiles.0.grid', null);
});
