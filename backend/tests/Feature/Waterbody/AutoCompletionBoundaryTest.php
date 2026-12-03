<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\WaterbodyAutoBoundary;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use Illuminate\Support\Facades\DB;

function autoBoundaryFeature(string $record, string $source = 'hydrolakes-v10', string $kind = 'lake'): array
{
    return [
        'type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[24, 61], [24.00005, 61.00001], [24.0001, 61], [24.01, 61], [24.01, 61.01], [24, 61.01], [24, 61]]]],
        'properties' => ['source' => $source, 'source_id' => $record, 'kind' => $kind, 'area_m2' => 100000, 'name' => 'Synthetic source contour'],
    ];
}

function importAutoBoundary(array $feature): string
{
    app(WaterbodyImporter::class)->import([json_encode($feature, JSON_THROW_ON_ERROR)]);

    return WaterbodyId::for($feature['properties']['source'], $feature['properties']['source_id']);
}

it('provides a separate unsimplified source contour to guests with an exact geometry receipt', function (): void {
    $feature = autoBoundaryFeature('auto-raw');
    $feature['properties']['names'] = ['ru' => 'Проверенный контур'];
    $feature['properties']['name_provenance'] = ['licence' => 'CC BY 4.0', 'attribution' => 'Synthetic source fixture'];
    $id = importAutoBoundary($feature);
    $data = $this->getJson('/api/v1/waterbodies/' . $id)->assertOk()->json('data');
    expect($data['name'])->toBe('Synthetic source contour')
        ->and($data['names']['ru'])->toBe('Проверенный контур')
        ->and($data['name_sources']['ru']['record'])->toBe('auto-raw');
    $receipt = $data['auto_completion_boundary'];
    expect($receipt['schema_version'])->toBe('waterbody-auto-boundary/v1')
        ->and($receipt['waterbody_id'])->toBe($id)
        ->and($receipt['status'])->toBe('available')
        ->and($receipt['basis'])->toBe('mapped_source_contour')
        ->and($receipt['reason'])->toBeNull()
        ->and($receipt['source'])->toBe(['id' => 'hydrolakes-v10', 'record' => 'auto-raw'])
        ->and($receipt['geometry_sha256'])->toBe(hash('sha256', $receipt['geometry_json']));
    $raw = json_decode($receipt['geometry_json'], true, 512, JSON_THROW_ON_ERROR);
    expect($raw['type'])->toBe('MultiPolygon')
        ->and(count($raw['coordinates'][0][0]))->toBeGreaterThan(count($data['geometry']['coordinates'][0][0]));
    $revision = hash('sha256', json_encode([$id, 'lake', 'hydrolakes-v10', 'auto-raw', $receipt['geometry_sha256']], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR));
    expect($receipt['revision'])->toBe($revision);
});

it('keeps a stable receipt on reimport and changes it when the served source contour changes', function (): void {
    $feature = autoBoundaryFeature('auto-revision');
    $id = importAutoBoundary($feature);
    $first = $this->getJson('/api/v1/waterbodies/' . $id)->assertOk()->json('data.auto_completion_boundary');
    importAutoBoundary($feature);
    $same = $this->getJson('/api/v1/waterbodies/' . $id)->assertOk()->json('data.auto_completion_boundary');
    expect($same['revision'])->toBe($first['revision']);
    $feature['geometry']['coordinates'][0][1][1] = 61.00002;
    importAutoBoundary($feature);
    $changed = $this->getJson('/api/v1/waterbodies/' . $id)->assertOk()->json('data.auto_completion_boundary');
    expect($changed['geometry_sha256'])->not->toBe($first['geometry_sha256'])
        ->and($changed['revision'])->not->toBe($first['revision']);
});

it('does not upgrade an unverified source polygon to a complete source contour', function (): void {
    $id = importAutoBoundary(autoBoundaryFeature('unknown-contour', 'synthetic-unverified'));
    $this->getJson('/api/v1/waterbodies/' . $id)->assertOk()
        ->assertJsonPath('data.geometry.type', 'MultiPolygon')
        ->assertJsonPath('data.auto_completion_boundary.status', 'unavailable')
        ->assertJsonPath('data.auto_completion_boundary.reason', 'source_contour_unavailable')
        ->assertJsonPath('data.auto_completion_boundary.geometry_json', null)
        ->assertJsonPath('data.auto_completion_boundary.geometry_sha256', null)
        ->assertJsonPath('data.auto_completion_boundary.revision', null);
});

it('does not treat a river axis as the boundary of the original waterbody', function (): void {
    $feature = autoBoundaryFeature('axis-contour', kind: 'river');
    $feature['geometry'] = ['type' => 'LineString', 'coordinates' => [[24, 61], [24.1, 61.1]]];
    $feature['properties']['area_m2'] = null;
    $id = importAutoBoundary($feature);
    $this->getJson('/api/v1/waterbodies/' . $id)->assertOk()
        ->assertJsonPath('data.geometry.type', 'MultiLineString')
        ->assertJsonPath('data.auto_completion_boundary.status', 'unavailable')
        ->assertJsonPath('data.auto_completion_boundary.basis', null);
});

it('does not use a lightweight nearby preview as a full source contour', function (): void {
    importAutoBoundary(autoBoundaryFeature('preview-only'));
    $this->getJson('/api/v1/waterbodies/nearby?lat=61.001&lon=24.001&radius_m=3000')
        ->assertOk()
        ->assertJsonPath('data.0.geometry', null)
        ->assertJsonPath('data.0.auto_completion_boundary', null);
});


it('fails closed on malformed source contour JSON instead of issuing a usable receipt', function (string $geometry): void {
    $boundary = WaterbodyAutoBoundary::fromStoredContour('10000000-0000-4000-8000-000000000001', 'lake', 'hydrolakes-v10', 'source-record', $geometry);
    expect($boundary->status)->toBe('unavailable')
        ->and($boundary->geometryJson)->toBeNull()
        ->and($boundary->geometrySha256)->toBeNull()
        ->and($boundary->revision)->toBeNull();
})->with([
    'invalid JSON' => ['{'],
    'array root' => ['[]'],
    'empty polygons' => ['{"type":"MultiPolygon","coordinates":[]}'],
    'empty polygon' => ['{"type":"MultiPolygon","coordinates":[[]]}'],
    'empty ring' => ['{"type":"MultiPolygon","coordinates":[[[]]]}'],
    'object coordinates' => ['{"type":"MultiPolygon","coordinates":{"0":[[[24,61],[25,61],[25,62],[24,61]]]}}'],
    'unclosed ring' => ['{"type":"MultiPolygon","coordinates":[[[[24,61],[25,61],[25,62],[24,62]]]]}'],
    'null ordinate' => ['{"type":"MultiPolygon","coordinates":[[[[null,61],[25,61],[25,62],[null,61]]]]}'],
    'outside longitude' => ['{"type":"MultiPolygon","coordinates":[[[[181,61],[182,61],[182,62],[181,61]]]]}'],
    'collapsed ring' => ['{"type":"MultiPolygon","coordinates":[[[[24,61],[24,61],[24,61],[24,61]]]]}'],
]);

it('does not issue source receipts for unsupported river and marine contours', function (string $kind): void {
    $geometry = '{"type":"MultiPolygon","coordinates":[[[[24,61],[25,61],[25,62],[24,61]]]]}';
    $boundary = WaterbodyAutoBoundary::fromStoredContour('10000000-0000-4000-8000-000000000001', $kind, 'hydrolakes-v10', 'source-record', $geometry);
    expect($boundary->status)->toBe('unavailable')->and($boundary->geometryJson)->toBeNull();
})->with(['river', 'sea', 'ocean']);


it('retains exact valid contour bytes including holes and mixed numeric closure', function (): void {
    $geometry = '{"type":"MultiPolygon","coordinates":[[[[24,61],[25,61],[25,62],[24,61.0]],[[24.001,61.001],[24.001001,61.001],[24.001001,61.001001],[24.001,61.001]]]]}';
    $boundary = WaterbodyAutoBoundary::fromStoredContour('10000000-0000-4000-8000-000000000001', 'lake', 'hydrolakes-v10', 'source-record', $geometry);
    expect($boundary->status)->toBe('available')->and($boundary->geometryJson)->toBe($geometry)
        ->and($boundary->geometrySha256)->toBe(hash('sha256', $geometry));
});

it('does not serve a receipt for a topologically invalid stored surface', function (): void {
    $id = importAutoBoundary(autoBoundaryFeature('invalid-topology'));
    DB::update("UPDATE waterbodies SET geom = ST_GeomFromText('MULTIPOLYGON(((24 61,24.01 61.01,24.01 61,24 61.01,24 61)))',4326) WHERE id = ?", [$id]);
    $this->getJson('/api/v1/waterbodies/' . $id)->assertOk()
        ->assertJsonPath('data.auto_completion_boundary.status', 'unavailable')
        ->assertJsonPath('data.auto_completion_boundary.geometry_json', null);
});
