<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\MeasuredRelief;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;

function insertReliefZone(string $owner, string $source, string $wkt, float $min, float $max, ?string $survey = 'S1'): void
{
    DB::insert('INSERT INTO waterbody_depth_zones (dataset_id,source_id,lake_ref,survey_ref,waterbody_id,depth_min_m,depth_max_m,geom) VALUES (?,?,?,?,?,?,?,ST_Multi(ST_GeomFromText(?,4326)))', ['syke-depth-areas', $source, 'L1', $survey, $owner, $min, $max, $wkt]);
}

beforeEach(function (): void {
    Http::preventStrayRequests();
    $this->waterbody = (string) Str::uuid();
    DB::insert("INSERT INTO waterbodies (id,source,source_id,kind,geom,centroid,area_m2,created_at,updated_at) VALUES (?,'hydrolakes-v10',?,'lake',ST_Multi(ST_MakeEnvelope(24,61,24.1,61.1,4326)),ST_SetSRID(ST_MakePoint(24.05,61.05),4326),1000,now(),now())", [$this->waterbody, (string) Str::uuid()]);
    DB::table('data_providers')->where('id', 'syke-depth-areas')->update(['enabled' => true]);
    DB::table('bathymetry_datasets')->insert([
        'id' => 'syke-depth-areas', 'provider' => 'Synthetic measured source', 'title' => 'Synthetic relief test',
        'kind' => 'measured_depth_zones', 'mode' => 'A', 'licence' => 'CC BY 4.0', 'attribution' => 'Synthetic',
        'source_srid' => 4326, 'data_date' => '2020-01-01', 'quality' => 'measured', 'vertical_reference' => 'survey reference level',
        'input_sha256' => str_repeat('a', 64), 'file_sha256' => str_repeat('b', 64), 'imported_at' => now(),
    ]);
});

it('derives a closed depression candidate from raw polygons and preserves provenance without writes', function (): void {
    insertReliefZone($this->waterbody, 'center', 'POLYGON((24.02 61.02,24.04 61.02,24.04 61.04,24.02 61.04,24.02 61.02))', 8, 10);
    insertReliefZone($this->waterbody, 'ring', 'POLYGON((24.01 61.01,24.05 61.01,24.05 61.05,24.01 61.05,24.01 61.01),(24.02 61.02,24.02 61.04,24.04 61.04,24.04 61.02,24.02 61.02))', 1, 3);
    $before = DB::table('waterbody_depth_zones')->get()->toJson();
    $report = app(MeasuredRelief::class)->analyse($this->waterbody, 'syke-depth-areas');
    expect($report['status'])->toBe('available')->and($report['transitions'])->toHaveCount(1)
        ->and($report['extrema'])->toBe([['zone' => 'source:center', 'kind' => 'local_depression_candidate', 'neighbors' => ['source:ring']]])
        ->and($report['source_sha256'])->toBe(str_repeat('b', 64))->and($report['water_level_adjustment'])->toBe('not_applied')
        ->and($report['not_for_navigation'])->toBeTrue();
    expect(DB::table('waterbody_depth_zones')->get()->toJson())->toBe($before);
    $this->artisan('bathymetry:analyse-relief', ['waterbody' => $this->waterbody, 'dataset' => 'syke-depth-areas'])->assertExitCode(0);
    Http::assertNothingSent();
});

it('does not join a corner gaps overlapping interiors or unrelated surveys', function (): void {
    insertReliefZone($this->waterbody, 'a', 'POLYGON((24.01 61.01,24.02 61.01,24.02 61.02,24.01 61.02,24.01 61.01))', 1, 2);
    insertReliefZone($this->waterbody, 'corner', 'POLYGON((24.02 61.02,24.03 61.02,24.03 61.03,24.02 61.03,24.02 61.02))', 8, 10);
    insertReliefZone($this->waterbody, 'overlap', 'POLYGON((24.015 61.015,24.025 61.015,24.025 61.025,24.015 61.025,24.015 61.015))', 8, 10);
    insertReliefZone($this->waterbody, 'other-survey', 'POLYGON((24.01 61.02,24.02 61.02,24.02 61.03,24.01 61.03,24.01 61.02))', 8, 10, 'S2');
    insertReliefZone($this->waterbody, 'unknown-survey', 'POLYGON((24.00 61.01,24.01 61.01,24.01 61.02,24.00 61.02,24.00 61.01))', 8, 10, null);
    $report = app(MeasuredRelief::class)->analyse($this->waterbody, 'syke-depth-areas');
    expect($report['transitions'])->toBe([])->and($report['extrema'])->toBe([])->and($report['excluded_zone_count'])->toBe(4);
});

it('does not infer terrain from overall depth and obeys the provider registry and dataset mode', function (): void {
    $engine = app(MeasuredRelief::class);
    expect($engine->analyse($this->waterbody, 'syke-depth-areas')['status'])->toBe('insufficient_data');
    DB::table('data_providers')->where('id', 'syke-depth-areas')->update(['enabled' => false]);
    expect(fn() => $engine->analyse($this->waterbody, 'syke-depth-areas'))->toThrow(InvalidArgumentException::class);
    DB::table('data_providers')->where('id', 'syke-depth-areas')->update(['enabled' => true]);
    DB::table('bathymetry_datasets')->where('id', 'syke-depth-areas')->update(['mode' => 'C']);
    expect(fn() => $engine->analyse($this->waterbody, 'syke-depth-areas'))->toThrow(InvalidArgumentException::class);
});


it('withholds extrema when contradictory polygons overlap within one survey', function (): void {
    insertReliefZone($this->waterbody, 'center', 'POLYGON((24.02 61.02,24.04 61.02,24.04 61.04,24.02 61.04,24.02 61.02))', 8, 10);
    insertReliefZone($this->waterbody, 'ring', 'POLYGON((24.01 61.01,24.05 61.01,24.05 61.05,24.01 61.05,24.01 61.01),(24.02 61.02,24.02 61.04,24.04 61.04,24.04 61.02,24.02 61.02))', 1, 3);
    insertReliefZone($this->waterbody, 'conflict', 'POLYGON((24.025 61.025,24.035 61.025,24.035 61.035,24.025 61.035,24.025 61.025))', 0, 1);
    $report = app(MeasuredRelief::class)->analyse($this->waterbody, 'syke-depth-areas');
    expect($report['extrema'])->toBe([])->and($report['excluded_zone_count'])->toBe(2);
});


it('refuses oversized scopes without treating a truncated neighborhood as complete', function (): void {
    DB::insert("INSERT INTO waterbody_depth_zones (dataset_id,source_id,lake_ref,survey_ref,waterbody_id,depth_min_m,depth_max_m,geom) SELECT 'syke-depth-areas',i::text,'L1','S1',?,1,2,ST_Multi(ST_MakeEnvelope(24,61,24.001,61.001,4326)) FROM generate_series(1,?) i", [$this->waterbody, MeasuredRelief::MAX_ZONES + 1]);
    $report = app(MeasuredRelief::class)->analyse($this->waterbody, 'syke-depth-areas');
    expect($report['status'])->toBe('scope_too_large')->and($report['transitions'])->toBe([])->and($report['extrema'])->toBe([]);
});

it('exports source-equivalent polygons and shared boundaries with stable logical IDs and a content revision', function (): void {
    insertReliefZone($this->waterbody, 'center', 'POLYGON((24.02 61.02,24.04 61.02,24.04 61.04,24.02 61.04,24.02 61.02))', 8, 10);
    insertReliefZone($this->waterbody, 'ring', 'POLYGON((24.01 61.01,24.05 61.01,24.05 61.05,24.01 61.05,24.01 61.01),(24.02 61.02,24.02 61.04,24.04 61.04,24.04 61.02,24.02 61.02))', 1, 3);
    $engine = app(MeasuredRelief::class);
    $first = $engine->analyse($this->waterbody, 'syke-depth-areas');
    expect($first['feature_collection']['type'])->toBe('FeatureCollection')
        ->and($first['feature_collection']['features'])->toHaveCount(2)
        ->and($first['revision'])->toMatch('/^[a-f0-9]{64}$/');
    foreach ($first['feature_collection']['features'] as $feature) {
        $geometry = json_encode($feature['geometry'], JSON_THROW_ON_ERROR);
        $source = $feature['properties']['provenance'];
        expect($source['attribution'])->toBe('Synthetic')->and($source['source_sha256'])->toBe(str_repeat('b', 64))
            ->and($source['not_for_navigation'])->toBeTrue();
        if ($feature['properties']['kind'] === 'depth_class_boundary') {
            $check = DB::selectOne("SELECT ST_CoveredBy(ST_GeomFromGeoJSON(?),ST_Boundary(geom)) AS covered, ST_Length(ST_GeomFromGeoJSON(?)) > 0 AS nonempty FROM waterbody_depth_zones WHERE source_id = 'center'", [$geometry, $geometry]);
            expect($check->covered)->toBeTrue()->and($check->nonempty)->toBeTrue();
            expect($feature['properties']['direction'])->toBe('shallower');
        } else {
            $check = DB::selectOne("SELECT ST_Equals(ST_GeomFromGeoJSON(?),geom) AS equal FROM waterbody_depth_zones WHERE source_id = 'center'", [$geometry]);
            expect($check->equal)->toBeTrue()->and($feature['properties']['depth_interval']['depth_min_m'])->toBe(8.0);
        }
    }
    expect($engine->analyse($this->waterbody, 'syke-depth-areas'))->toBe($first);
    // Physical IDs and pair operand order can change on re-import; source IDs do not.
    DB::statement('UPDATE waterbody_depth_zones SET id = -id');
    expect($engine->analyse($this->waterbody, 'syke-depth-areas'))->toBe($first);
    DB::statement('UPDATE waterbody_depth_zones SET geom = ST_Translate(geom,0.001,0)');
    $moved = $engine->analyse($this->waterbody, 'syke-depth-areas');
    expect($moved['revision'])->not->toBe($first['revision']);
    expect(array_column($moved['feature_collection']['features'], 'id'))->toBe(array_column($first['feature_collection']['features'], 'id'));
    DB::table('bathymetry_datasets')->where('id', 'syke-depth-areas')->update(['file_sha256' => str_repeat('c', 64)]);
    expect($engine->analyse($this->waterbody, 'syke-depth-areas')['revision'])->not->toBe($moved['revision']);
});


it('stores an idempotent snapshot and never calculates or serves stale geometry on read', function (): void {
    $snapshots = app(App\Modules\Waterbody\Application\ReliefSnapshots::class);
    expect($snapshots->read($this->waterbody, 'syke-depth-areas')['status'])->toBe('not_built');
    expect(DB::table('waterbody_relief_snapshots')->count())->toBe(0);
    insertReliefZone($this->waterbody, 'a', 'POLYGON((24.01 61.01,24.02 61.01,24.02 61.02,24.01 61.02,24.01 61.01))', 1, 2);
    insertReliefZone($this->waterbody, 'b', 'POLYGON((24.02 61.01,24.03 61.01,24.03 61.02,24.02 61.02,24.02 61.01))', 5, 7);
    $first = $snapshots->build($this->waterbody, 'syke-depth-areas');
    expect($first['status'])->toBe('current')->and($first['artifact']['feature_collection']['features'])->toHaveCount(1);
    expect($snapshots->read($this->waterbody, 'syke-depth-areas'))->toBe($first);
    expect($snapshots->build($this->waterbody, 'syke-depth-areas'))->toBe($first);
    DB::statement('UPDATE waterbody_depth_zones SET id = -id');
    expect($snapshots->read($this->waterbody, 'syke-depth-areas'))->toBe($first);
    DB::statement('UPDATE waterbody_depth_zones SET geom = ST_Translate(geom,0.001,0)');
    $stale = $snapshots->read($this->waterbody, 'syke-depth-areas');
    expect($stale['status'])->toBe('stale')->and($stale['artifact'])->toBeNull()->and($stale['revision'])->toBe($first['revision']);
    expect(DB::table('waterbody_relief_snapshots')->value('revision'))->toBe($first['revision']);
    $second = $snapshots->build($this->waterbody, 'syke-depth-areas');
    expect($second['status'])->toBe('current')->and($second['revision'])->not->toBe($first['revision']);
    $this->artisan('bathymetry:relief-snapshot', ['waterbody' => $this->waterbody, 'dataset' => 'syke-depth-areas'])->assertExitCode(0);
    Http::assertNothingSent();
});

it('invalidates snapshots for source metadata or zone edits additions and deletions', function (): void {
    $snapshots = app(App\Modules\Waterbody\Application\ReliefSnapshots::class);
    $snapshots->build($this->waterbody, 'syke-depth-areas');
    DB::table('bathymetry_datasets')->where('id', 'syke-depth-areas')->update(['quality' => 'revised']);
    expect($snapshots->read($this->waterbody, 'syke-depth-areas')['status'])->toBe('stale');
    $snapshots->build($this->waterbody, 'syke-depth-areas');
    insertReliefZone($this->waterbody, 'a', 'POLYGON((24.01 61.01,24.02 61.01,24.02 61.02,24.01 61.02,24.01 61.01))', 1, 2);
    expect($snapshots->read($this->waterbody, 'syke-depth-areas')['status'])->toBe('stale');
    $snapshots->build($this->waterbody, 'syke-depth-areas');
    DB::table('waterbody_depth_zones')->where('source_id', 'a')->update(['depth_max_m' => 3]);
    expect($snapshots->read($this->waterbody, 'syke-depth-areas')['status'])->toBe('stale');
    $snapshots->build($this->waterbody, 'syke-depth-areas');
    DB::table('waterbody_depth_zones')->delete();
    expect($snapshots->read($this->waterbody, 'syke-depth-areas')['status'])->toBe('stale');
    $current = $snapshots->build($this->waterbody, 'syke-depth-areas');
    expect($current['artifact']['status'])->toBe('insufficient_data')->and($current['artifact']['feature_collection']['features'])->toBe([]);
});

it('rechecks source permission after caching and rejects corrupted or foreign bound artifacts', function (): void {
    $snapshots = app(App\Modules\Waterbody\Application\ReliefSnapshots::class);
    $snapshots->build($this->waterbody, 'syke-depth-areas');
    DB::table('data_providers')->where('id', 'syke-depth-areas')->update(['enabled' => false]);
    expect(fn() => $snapshots->read($this->waterbody, 'syke-depth-areas'))->toThrow(InvalidArgumentException::class);
    DB::table('data_providers')->where('id', 'syke-depth-areas')->update(['enabled' => true]);
    $row = DB::table('waterbody_relief_snapshots')->first();
    $artifact = json_decode($row->artifact_json, true, flags: JSON_THROW_ON_ERROR);
    $artifact['waterbody_id'] = (string) Str::uuid();
    $artifact['revision'] = App\Modules\Waterbody\Domain\Relief\ReliefArtifact::revision($artifact);
    DB::table('waterbody_relief_snapshots')->update(['artifact_json' => json_encode($artifact, JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION), 'revision' => $artifact['revision']]);
    expect(fn() => $snapshots->read($this->waterbody, 'syke-depth-areas'))->toThrow(UnexpectedValueException::class);
    $repaired = $snapshots->build($this->waterbody, 'syke-depth-areas');
    expect($repaired['status'])->toBe('current')->and($repaired['artifact']['waterbody_id'])->toBe($this->waterbody);
    DB::table('waterbody_relief_snapshots')->update(['artifact_json' => '{']);
    expect(fn() => $snapshots->read($this->waterbody, 'syke-depth-areas'))->toThrow(JsonException::class);
    expect($snapshots->build($this->waterbody, 'syke-depth-areas')['status'])->toBe('current');
    DB::table('bathymetry_datasets')->where('id', 'syke-depth-areas')->delete();
    expect(DB::table('waterbody_relief_snapshots')->count())->toBe(0);
});

it('serves anonymous snapshot reads without building and never exposes stale disabled or corrupt geometry', function (): void {
    $url = '/api/v1/waterbodies/' . $this->waterbody . '/relief/syke-depth-areas';
    $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'not_built')->assertJsonPath('data.artifact', null);
    expect(DB::table('waterbody_relief_snapshots')->count())->toBe(0);
    app(App\Modules\Waterbody\Application\ReliefSnapshots::class)->build($this->waterbody, 'syke-depth-areas');
    $response = $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'current')->assertJsonPath('data.not_for_navigation', true);
    expect($response->headers->get('Cache-Control'))->toContain('no-store');
    $this->getJson(str_replace($this->waterbody, strtoupper($this->waterbody), $url))->assertOk()->assertJsonPath('data.status', 'current');
    DB::table('bathymetry_datasets')->where('id', 'syke-depth-areas')->update(['quality' => 'updated']);
    $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'stale')->assertJsonPath('data.artifact', null);
    app(App\Modules\Waterbody\Application\ReliefSnapshots::class)->build($this->waterbody, 'syke-depth-areas');
    DB::table('waterbody_relief_snapshots')->update(['artifact_json' => '{']);
    $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'unavailable')->assertJsonPath('data.artifact', null);
    DB::table('data_providers')->where('id', 'syke-depth-areas')->update(['enabled' => false]);
    $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'provider_disabled')->assertJsonPath('data.artifact', null);
    $this->getJson('/api/v1/waterbodies/' . Str::uuid() . '/relief/syke-depth-areas')->assertNotFound();
    $this->getJson('/api/v1/waterbodies/bad/relief/syke-depth-areas')->assertNotFound();
    $this->getJson('/api/v1/waterbodies/' . $this->waterbody . '/relief/unknown')->assertNotFound();
    $this->postJson($url)->assertStatus(405);
    Http::assertNothingSent();
});

it('withholds oversized delivery before decoding the stored artifact', function (): void {
    app(App\Modules\Waterbody\Application\ReliefSnapshots::class)->build($this->waterbody, 'syke-depth-areas');
    $json = DB::table('waterbody_relief_snapshots')->value('artifact_json');
    DB::table('waterbody_relief_snapshots')->update(['artifact_json' => $json . str_repeat(' ', App\Modules\Waterbody\Application\ReliefSnapshotQueries::MAX_BYTES)]);
    $this->getJson('/api/v1/waterbodies/' . $this->waterbody . '/relief/syke-depth-areas')->assertOk()
        ->assertJsonPath('data.status', 'delivery_too_large')->assertJsonPath('data.artifact', null);
});

/** @return list<string> */
function reliefBatchBodies(): array
{
    $ids = [];
    for ($i = 1; $i <= 3; $i++) {
        $id = '10000000-0000-4000-8000-' . str_pad((string) $i, 12, '0', STR_PAD_LEFT);
        DB::insert("INSERT INTO waterbodies (id,source,source_id,kind,geom,centroid,area_m2,created_at,updated_at) VALUES (?,'hydrolakes-v10',?,'lake',ST_Multi(ST_MakeEnvelope(24,61,24.1,61.1,4326)),ST_SetSRID(ST_MakePoint(24.05,61.05),4326),1000,now(),now())", [$id, 'relief-batch-' . $i]);
        insertReliefZone($id, 'batch-' . $i, 'POLYGON((24.01 61.01,24.02 61.01,24.02 61.02,24.01 61.02,24.01 61.01))', 1, 2);
        $ids[] = $id;
    }
    return $ids;
}

it('prepares bounded batches with a read-only plan and stable resume cursor', function (): void {
    $ids = reliefBatchBodies();
    $batch = app(App\Modules\Waterbody\Application\ReliefBatch::class);
    $plan = $batch->run('syke-depth-areas', 2, dryRun: true);
    expect(array_column($plan['records'], 'waterbody_id'))->toBe(array_slice($ids, 0, 2))
        ->and($plan['next_after'])->toBe($ids[1])->and($plan['has_more'])->toBeTrue();
    expect(DB::table('waterbody_relief_snapshots')->count())->toBe(0);
    $first = $batch->run('syke-depth-areas', 2);
    expect($first['status'])->toBe('completed')->and($first['failed'])->toBe(0)
        ->and(DB::table('waterbody_relief_snapshots')->count())->toBe(2);
    expect($batch->run('syke-depth-areas', 2))->toBe($first);
    $last = $batch->run('syke-depth-areas', 2, $first['next_after']);
    expect(array_column($last['records'], 'waterbody_id'))->toBe([$ids[2]])
        ->and($last['has_more'])->toBeFalse()->and(DB::table('waterbody_relief_snapshots')->count())->toBe(3);
    $this->artisan('bathymetry:build-relief', ['dataset' => 'syke-depth-areas', '--limit' => '2', '--dry-run' => true])->assertExitCode(0);
    Http::assertNothingSent();
});

it('reports a failed waterbody without rolling back completed snapshots or claiming full success', function (): void {
    $ids = reliefBatchBodies();
    DB::statement("UPDATE waterbody_depth_zones SET depth_max_m = 'Infinity'::float8 WHERE waterbody_id = ?", [$ids[1]]);
    $report = app(App\Modules\Waterbody\Application\ReliefBatch::class)->run('syke-depth-areas', 3);
    expect($report['status'])->toBe('partial')->and($report['failed'])->toBe(1)
        ->and($report['records'][1]['code'])->toBe('calculation_failed')
        ->and($report['next_after'])->toBe($ids[2])->and($report['has_more'])->toBeFalse();
    expect(DB::table('waterbody_relief_snapshots')->count())->toBe(2);
    expect(DB::table('waterbody_relief_snapshots')->where('waterbody_id', $ids[1])->exists())->toBeFalse();
    $this->artisan('bathymetry:build-relief', ['dataset' => 'syke-depth-areas', '--limit' => '3'])->assertExitCode(1);
});

it('rejects invalid batch bounds and revoked sources before writing', function (): void {
    reliefBatchBodies();
    $batch = app(App\Modules\Waterbody\Application\ReliefBatch::class);
    foreach ([0, 101] as $limit) {
        expect(fn() => $batch->run('syke-depth-areas', $limit))->toThrow(InvalidArgumentException::class);
    }
    expect(fn() => $batch->run('syke-depth-areas', 2, 'bad'))->toThrow(InvalidArgumentException::class);
    $this->artisan('bathymetry:build-relief', ['dataset' => 'syke-depth-areas', '--limit' => '1.5'])->assertExitCode(1);
    DB::table('data_providers')->where('id', 'syke-depth-areas')->update(['enabled' => false]);
    expect(fn() => $batch->run('syke-depth-areas', 2, dryRun: true))->toThrow(InvalidArgumentException::class);
    expect(DB::table('waterbody_relief_snapshots')->count())->toBe(0);
});

it('analyses complete survey scopes independently with explicit provenance and stable identity', function (): void {
    $polygon = 'POLYGON((24.02 61.02,24.04 61.02,24.04 61.04,24.02 61.04,24.02 61.02))';
    insertReliefZone($this->waterbody, 'first', $polygon, 1, 2, 'S1');
    insertReliefZone($this->waterbody, 'second', $polygon, 8, 10, 'S2');
    insertReliefZone($this->waterbody, 'unknown', $polygon, 8, 10, null);
    $sources = app(App\Modules\Waterbody\Application\MeasuredReliefSource::class);
    $scopes = $sources->scopes($this->waterbody, 'syke-depth-areas');
    expect($scopes)->toHaveCount(2)->and($sources->scopes(strtoupper($this->waterbody), 'syke-depth-areas'))->toBe($scopes);
    foreach ($scopes as $scope) {
        $report = app(MeasuredRelief::class)->analyse($this->waterbody, 'syke-depth-areas', $scope['key']);
        expect($report['schema_version'])->toBe('measured-relief-artifact/v3')
            ->and($report['scope'])->toBe($scope)->and($report['zone_count'])->toBe(1)
            ->and($report['analysed_zone_count'])->toBe(1)->and($report['excluded_zone_count'])->toBe(0)
            ->and($report['zones'][0]['survey_ref'])->toBe($scope['survey_ref']);
    }
    expect(app(MeasuredRelief::class)->analyse($this->waterbody, 'syke-depth-areas')['schema_version'])->toBe('measured-relief-artifact/v2');
    expect(fn() => app(MeasuredRelief::class)->analyse($this->waterbody, 'syke-depth-areas', str_repeat('0', 64)))->toThrow(App\Modules\Waterbody\Application\ReliefSourceException::class);
    $this->artisan('bathymetry:analyse-relief', ['waterbody' => $this->waterbody, 'dataset' => 'syke-depth-areas', '--list-scopes' => true])->assertExitCode(0);
    DB::table('data_providers')->where('id', 'syke-depth-areas')->update(['enabled' => false]);
    expect(fn() => $sources->scopes($this->waterbody, 'syke-depth-areas'))->toThrow(App\Modules\Waterbody\Application\ReliefSourceException::class);
});

it('retains the calculation budget for a whole survey without truncating it', function (): void {
    DB::insert("INSERT INTO waterbody_depth_zones (dataset_id,source_id,lake_ref,survey_ref,waterbody_id,depth_min_m,depth_max_m,geom) SELECT 'syke-depth-areas','bulk-' || n,'L1','large',?,1,2,ST_Multi(ST_MakeEnvelope(24,61,24.01,61.01,4326)) FROM generate_series(1,2001) n", [$this->waterbody]);
    insertReliefZone($this->waterbody, 'small', 'POLYGON((24.02 61.02,24.04 61.02,24.04 61.04,24.02 61.04,24.02 61.02))', 1, 2, 'small');
    $sources = app(App\Modules\Waterbody\Application\MeasuredReliefSource::class);
    foreach ($sources->scopes($this->waterbody, 'syke-depth-areas') as $scope) {
        $report = app(MeasuredRelief::class)->analyse($this->waterbody, 'syke-depth-areas', $scope['key']);
        expect($report['zone_count'])->toBe($scope['zone_count'])
            ->and($report['status'])->toBe($scope['survey_ref'] === 'large' ? 'scope_too_large' : 'insufficient_data');
    }
    expect(DB::table('waterbody_relief_snapshots')->count())->toBe(0);
});

it('stores survey snapshots separately and exposes bound read-only API responses', function (): void {
    $polygon = 'POLYGON((24.02 61.02,24.04 61.02,24.04 61.04,24.02 61.04,24.02 61.02))';
    insertReliefZone($this->waterbody, 's1', $polygon, 1, 2, 'S1');
    insertReliefZone($this->waterbody, 's2', $polygon, 8, 10, 'S2');
    $snapshots = app(App\Modules\Waterbody\Application\ReliefSnapshots::class);
    $whole = $snapshots->build($this->waterbody, 'syke-depth-areas');
    $scopes = $whole['available_scopes'];
    $url = '/api/v1/waterbodies/' . $this->waterbody . '/relief/syke-depth-areas';
    foreach ($scopes as $scope) {
        $this->getJson($url . '?scope=' . $scope['key'])->assertOk()->assertJsonPath('data.status', 'not_built')->assertJsonPath('data.scope_key', $scope['key']);
        $part = $snapshots->build($this->waterbody, 'syke-depth-areas', $scope['key']);
        expect($part)->toBe($snapshots->build($this->waterbody, 'syke-depth-areas', $scope['key']));
        $this->getJson($url . '?scope=' . $scope['key'])->assertOk()->assertJsonPath('data.schema_version', 'measured-relief-snapshot/v2')
            ->assertJsonPath('data.artifact.schema_version', 'measured-relief-artifact/v3')->assertJsonPath('data.artifact.scope.key', $scope['key']);
        expect($snapshots->read($this->waterbody, 'syke-depth-areas', 1, $scope['key'])['status'])->toBe('delivery_too_large');
    }
    expect(DB::table('waterbody_relief_snapshots')->count())->toBe(3)
        ->and($snapshots->read($this->waterbody, 'syke-depth-areas'))->toBe($whole);
    foreach (['bad', str_repeat('0', 64), 'waterbody', ''] as $invalid) {
        $this->getJson($url . '?scope=' . $invalid)->assertNotFound();
    }
    $this->getJson($url . '?scope[]=bad')->assertNotFound();
    $this->artisan('bathymetry:relief-snapshot', ['waterbody' => $this->waterbody, 'dataset' => 'syke-depth-areas', '--scope' => $scopes[0]['key'], '--build' => true])->assertExitCode(0);
    $foreign = DB::table('waterbody_relief_snapshots')->where('scope_key', $scopes[1]['key'])->first();
    DB::table('waterbody_relief_snapshots')->where('scope_key', $scopes[0]['key'])->update(['artifact_json' => $foreign->artifact_json, 'revision' => $foreign->revision]);
    $this->getJson($url . '?scope=' . $scopes[0]['key'])->assertOk()->assertJsonPath('data.status', 'unavailable')->assertJsonPath('data.artifact', null);
    expect($snapshots->build($this->waterbody, 'syke-depth-areas', $scopes[0]['key'])['status'])->toBe('current');
    DB::table('waterbody_depth_zones')->where('survey_ref', $scopes[0]['survey_ref'])->update(['depth_max_m' => 12]);
    expect($snapshots->read($this->waterbody, 'syke-depth-areas', scope: $scopes[0]['key'])['status'])->toBe('stale')
        ->and($snapshots->read($this->waterbody, 'syke-depth-areas', scope: $scopes[1]['key'])['status'])->toBe('current');
    DB::table('data_providers')->where('id', 'syke-depth-areas')->update(['enabled' => false]);
    $this->getJson($url . '?scope=' . $scopes[1]['key'])->assertOk()->assertJsonPath('data.status', 'provider_disabled')->assertJsonPath('data.artifact', null)->assertJsonPath('data.available_scopes', []);
    Http::assertNothingSent();
});

it('preserves whole-waterbody snapshots when migrating the cache key', function (): void {
    $snapshots = app(App\Modules\Waterbody\Application\ReliefSnapshots::class);
    $whole = $snapshots->build($this->waterbody, 'syke-depth-areas');
    $migration = require app_path('Modules/Waterbody/Infrastructure/Database/Migrations/2026_12_04_150000_add_relief_snapshot_scopes.php');
    $deliveryMigration = require app_path('Modules/Waterbody/Infrastructure/Database/Migrations/2026_12_04_160000_create_relief_delivery_pages.php');
    $deliveryMigration->down();
    $migration->down();
    $original = DB::table('waterbody_relief_snapshots')->first();
    $migration->up();
    $deliveryMigration->up();
    expect($snapshots->read($this->waterbody, 'syke-depth-areas'))->toBe($whole)
        ->and(DB::table('waterbody_relief_snapshots')->value('artifact_json'))->toBe($original->artifact_json);
});

it('delivers complete relief features in revision-bound pages without modifying the stored artifact', function (): void {
    insertReliefZone($this->waterbody, 'center', 'POLYGON((24.02 61.02,24.04 61.02,24.04 61.04,24.02 61.04,24.02 61.02))', 8, 10);
    insertReliefZone($this->waterbody, 'ring', 'POLYGON((24.01 61.01,24.05 61.01,24.05 61.05,24.01 61.05,24.01 61.01),(24.02 61.02,24.02 61.04,24.04 61.04,24.04 61.02,24.02 61.02))', 1, 3);
    $snapshots = app(App\Modules\Waterbody\Application\ReliefSnapshots::class);
    $scope = app(App\Modules\Waterbody\Application\MeasuredReliefSource::class)->scopes($this->waterbody, 'syke-depth-areas')[0]['key'];
    $stored = $snapshots->build($this->waterbody, 'syke-depth-areas', $scope);
    $before = DB::table('waterbody_relief_snapshots')->get()->toJson();
    $url = '/api/v1/waterbodies/' . $this->waterbody . '/relief/syke-depth-areas/pages?scope=' . $scope . '&limit=1';
    $first = $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'current')->assertJsonPath('data.next_offset', 1);
    expect($first->headers->get('Cache-Control'))->toContain('no-store');
    $revision = $first->json('data.revision');
    $second = $this->getJson($url . '&offset=1&revision=' . $revision)->assertOk()->assertJsonPath('data.next_offset', null);
    expect([...$first->json('data.features'), ...$second->json('data.features')])->toBe(json_decode(json_encode($stored['artifact']['feature_collection']['features'], JSON_THROW_ON_ERROR), true, flags: JSON_THROW_ON_ERROR))
        ->and(DB::table('waterbody_relief_snapshots')->get()->toJson())->toBe($before);
    $this->getJson($url . '&offset=1')->assertNotFound();
    $this->getJson($url . '&offset=99&revision=' . $revision)->assertNotFound();
    $this->getJson($url . '&offset=1&revision=' . str_repeat('0', 64))->assertOk()->assertJsonPath('data.status', 'revision_changed')->assertJsonPath('data.features', []);
    DB::table('waterbody_depth_zones')->where('source_id', 'center')->update(['depth_max_m' => 11]);
    $this->getJson($url . '&offset=1&revision=' . $revision)->assertOk()->assertJsonPath('data.status', 'stale')->assertJsonPath('data.features', []);
    $snapshots->build($this->waterbody, 'syke-depth-areas', $scope);
    $this->getJson($url . '&offset=1&revision=' . $revision)->assertOk()->assertJsonPath('data.status', 'revision_changed')->assertJsonPath('data.features', []);
    DB::table('data_providers')->where('id', 'syke-depth-areas')->update(['enabled' => false]);
    $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'provider_disabled')->assertJsonPath('data.features', []);
    Http::assertNothingSent();
});

it('bounds page bytes without clipping a feature or returning a nonadvancing cursor', function (): void {
    insertReliefZone($this->waterbody, 'center', 'POLYGON((24.02 61.02,24.04 61.02,24.04 61.04,24.02 61.04,24.02 61.02))', 8, 10);
    insertReliefZone($this->waterbody, 'ring', 'POLYGON((24.01 61.01,24.05 61.01,24.05 61.05,24.01 61.05,24.01 61.01),(24.02 61.02,24.02 61.04,24.04 61.04,24.04 61.02,24.02 61.02))', 1, 3);
    $snapshot = app(App\Modules\Waterbody\Application\ReliefSnapshots::class)->build($this->waterbody, 'syke-depth-areas');
    $artifact = $snapshot['artifact'];
    foreach ($artifact['feature_collection']['features'] as &$feature) {
        $feature['properties']['test_padding'] = str_repeat('x', 600000);
    }
    unset($feature);
    $save = function (array $artifact): void {
        $artifact['revision'] = App\Modules\Waterbody\Domain\Relief\ReliefArtifact::revision($artifact);
        DB::table('waterbody_relief_snapshots')->update(['artifact_json' => json_encode($artifact, JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION), 'revision' => $artifact['revision']]);
    };
    $save($artifact);
    app(App\Modules\Waterbody\Application\ReliefSnapshots::class)->build($this->waterbody, 'syke-depth-areas');
    $url = '/api/v1/waterbodies/' . $this->waterbody . '/relief/syke-depth-areas/pages';
    $response = $this->getJson($url)->assertOk()->assertJsonPath('data.next_offset', 1);
    expect(strlen($response->getContent()))->toBeLessThanOrEqual(App\Modules\Waterbody\Application\ReliefPages::MAX_PAGE_BYTES)
        ->and($response->json('data.features'))->toHaveCount(1);
    $artifact['feature_collection']['features'][0]['properties']['test_padding'] = str_repeat('x', 1200000);
    $save($artifact);
    app(App\Modules\Waterbody\Application\ReliefSnapshots::class)->build($this->waterbody, 'syke-depth-areas');
    $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'delivery_too_large')->assertJsonPath('data.features', [])->assertJsonPath('data.next_offset', null);
    foreach (['offset=-1', 'offset=01', 'limit=101', 'limit[]=1', 'revision=', 'scope=bad'] as $query) {
        $this->getJson($url . '?' . $query)->assertNotFound();
    }
});

it('reads prepared pages without selecting the full artifact and repairs missing or corrupt pages only on explicit build', function (): void {
    insertReliefZone($this->waterbody, 'center', 'POLYGON((24.02 61.02,24.04 61.02,24.04 61.04,24.02 61.04,24.02 61.02))', 8, 10);
    insertReliefZone($this->waterbody, 'ring', 'POLYGON((24.01 61.01,24.05 61.01,24.05 61.05,24.01 61.05,24.01 61.01),(24.02 61.02,24.02 61.04,24.04 61.04,24.04 61.02,24.02 61.02))', 1, 3);
    $snapshots = app(App\Modules\Waterbody\Application\ReliefSnapshots::class);
    $built = $snapshots->build($this->waterbody, 'syke-depth-areas');
    $url = '/api/v1/waterbodies/' . $this->waterbody . '/relief/syke-depth-areas/pages';
    DB::enableQueryLog();
    $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'current');
    $queries = DB::getQueryLog();
    DB::disableQueryLog();
    foreach ($queries as $query) {
        expect(strtolower($query['query']))->not->toContain('artifact_json')->not->toContain('st_asgeojson');
    }
    DB::table('waterbody_relief_pages')->where('feature_offset', 0)->update(['payload' => '{']);
    $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'unavailable')->assertJsonPath('data.features', []);
    expect($snapshots->build($this->waterbody, 'syke-depth-areas'))->toBe($built);
    $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'current');
    DB::table('waterbody_relief_pages')->where('feature_offset', 0)->delete();
    $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'unavailable')->assertJsonPath('data.features', []);
    $snapshots->build($this->waterbody, 'syke-depth-areas');
    $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'current');
    DB::table('waterbody_relief_pages')->delete();
    $this->getJson($url)->assertOk()->assertJsonPath('data.status', 'not_built')->assertJsonPath('data.features', []);
    expect(DB::table('waterbody_relief_pages')->count())->toBe(0);
});
