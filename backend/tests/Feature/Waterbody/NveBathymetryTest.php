<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\NveBathymetryImporter;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use Illuminate\Support\Facades\DB;

function nveHeader(): string
{
    return json_encode(['dataset' => ['id' => 'nve-depth-observations', 'input_sha256' => str_repeat('a', 64)]], JSON_THROW_ON_ERROR);
}

function nveSurvey(int $lake, float $lon, string $status = 'published'): string
{
    $feature = json_decode(depthZone('1', $lon, 61.001, 0, 10), true, 512, JSON_THROW_ON_ERROR);
    $feature['kind'] = 'survey_catalogue';
    $feature['properties'] = ['objectid' => $lake, 'vatnlnr' => $lake, 'review_status' => $status, 'oppmaltaar' => 1965, 'oppmaltvannstand_m' => 1111.3];

    return json_encode($feature, JSON_THROW_ON_ERROR);
}

function nveObservation(int $id, int $lake, float $lon, float $value, string $status = 'published', bool $contour = false): string
{
    return json_encode([
        'kind' => $contour ? 'depth_contours' : 'depth_points', 'type' => 'Feature',
        'properties' => ['objectid' => $id, 'vatnlnr' => $lake, 'dybde_m' => $value, 'review_status' => $status],
        'geometry' => $contour
            ? ['type' => 'LineString', 'coordinates' => [[$lon, 61.002], [$lon + .001, 61.002]]]
            : ['type' => 'Point', 'coordinates' => [$lon, 61.002]],
    ], JSON_THROW_ON_ERROR);
}

it('imports points and contours with provenance but never invents measured polygons', function (): void {
    app(WaterbodyImporter::class)->import([depthLake('nve', 24, 61)]);
    $result = app(NveBathymetryImporter::class)->import([
        nveHeader(), nveSurvey(1, 24.001), nveSurvey(2, 25.001),
        nveObservation(1, 1, 24.002, 5), nveObservation(1, 1, 24.003, 10, contour: true),
        nveObservation(2, 2, 25.002, 8),
    ], str_repeat('b', 64));
    expect($result)->toBe(['dataset' => 'nve-depth-observations', 'observations' => 3, 'linked_observations' => 2, 'waterbodies' => 1, 'quarantined' => 0])
        ->and(DB::table('bathymetry_observations')->whereNull('waterbody_id')->count())->toBe(1)
        ->and(DB::table('waterbody_depth_zones')->count())->toBe(0);
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', 'nve') . '/depths')
        ->assertOk()->assertJsonPath('data.mode', 'C')->assertJsonPath('data.zones.features', []);
});

it('quarantines the whole suspect survey and retains original values for review', function (): void {
    app(NveBathymetryImporter::class)->import([
        nveHeader(), nveSurvey(394, 24.001, 'quarantined'),
        nveObservation(1, 394, 24.002, 1110.9), nveObservation(2, 394, 24.003, -1.5, 'quarantined'),
    ], str_repeat('b', 64));
    expect(DB::table('bathymetry_observations')->where('review_status', 'quarantined')->count())->toBe(2)
        ->and(DB::table('bathymetry_observations')->whereNotNull('depth_m')->count())->toBe(0)
        ->and((float) DB::table('bathymetry_observations')->where('source_id', 'depth_points:1')->value('source_value_m'))->toBe(1110.9);
});

it('rolls back invalid reimports and replaces successful imports without duplicating observations', function (): void {
    $importer = app(NveBathymetryImporter::class);
    $valid = [nveHeader(), nveSurvey(1, 24.001), nveObservation(1, 1, 24.002, 5)];
    $importer->import($valid, str_repeat('b', 64));
    expect(fn() => $importer->import([nveHeader(), nveObservation(1, 1, 24.002, -5)], str_repeat('c', 64)))
        ->toThrow(InvalidArgumentException::class);
    expect(DB::table('bathymetry_observations')->count())->toBe(1)
        ->and(DB::table('bathymetry_datasets')->value('file_sha256'))->toBe(str_repeat('b', 64));
    $importer->import($valid, str_repeat('d', 64));
    expect(DB::table('bathymetry_observations')->count())->toBe(1);
});

it('serves paginated observations without leaking quarantine or inventing precision', function (): void {
    app(WaterbodyImporter::class)->import([depthLake('nve', 24, 61)]);
    app(NveBathymetryImporter::class)->import([
        nveHeader(), nveSurvey(1, 24.001), nveSurvey(2, 24.004, 'quarantined'),
        nveObservation(1, 1, 24.002, 5), nveObservation(2, 1, 24.003, 10, contour: true),
        nveObservation(3, 2, 24.005, 1110.9, 'quarantined'),
    ], str_repeat('b', 64));
    $url = '/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', 'nve') . '/depth-observations';
    $first = $this->getJson($url . '?limit=1')->assertOk()->assertJsonCount(1, 'data.observations.features')
        ->assertJsonPath('data.observations.features.0.geometry.type', 'LineString')
        ->assertJsonPath('data.observations.features.0.properties.depth_m', 10)
        ->assertJsonPath('data.observations.features.0.properties.vertical_datum_verified', false)
        ->assertJsonPath('data.withheld_observations', 1)->assertJsonPath('data.suitable_for_precise_cast', false);
    $cursor = $first->json('data.next_cursor');
    $this->getJson($url . '?limit=1&after=' . urlencode($cursor))->assertOk()
        ->assertJsonPath('data.observations.features.0.geometry.type', 'Point')->assertJsonPath('data.next_cursor', null);
    $this->getJson($url . '?limit=501')->assertUnprocessable();
    $this->getJson($url . '?after=arbitrary')->assertUnprocessable();
});

it('honours the provider switch without deleting source observations', function (): void {
    app(WaterbodyImporter::class)->import([depthLake('nve', 24, 61)]);
    app(NveBathymetryImporter::class)->import([nveHeader(), nveSurvey(1, 24.001), nveObservation(1, 1, 24.002, 5)], str_repeat('b', 64));
    DB::table('data_providers')->where('id', 'nve-depth-observations')->update(['enabled' => false]);
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', 'nve') . '/depth-observations')
        ->assertOk()->assertJsonPath('data.source_enabled', false)->assertJsonPath('data.observations.features', []);
    expect(DB::table('bathymetry_observations')->count())->toBe(1);
});
