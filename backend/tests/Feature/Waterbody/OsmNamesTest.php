<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\OsmNamesImporter;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use Illuminate\Support\Facades\DB;

/** A square lake of $size degrees at (lon, lat) with the given area. */
function osmLake(string $id, float $lon, float $lat, float $areaM2, ?string $name = null, float $size = 0.01): string
{
    return json_encode([
        'type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[$lon, $lat], [$lon + $size, $lat], [$lon + $size, $lat + $size], [$lon, $lat + $size], [$lon, $lat]]]],
        'properties' => [
            'source' => 'hydrolakes-v10', 'source_id' => $id, 'name' => $name, 'country_code' => 'EE', 'country_name' => 'Estonia',
            'kind' => 'lake', 'area_m2' => $areaM2, 'shore_length_m' => 4000.0, 'volume_m3' => null, 'volume_status' => null,
            'depth_avg_m' => null, 'depth_avg_status' => null, 'elevation_m' => 30.0,
        ],
    ], JSON_THROW_ON_ERROR);
}

/** @param array<string, mixed> $overrides */
function osmHeader(string $region = 'europe/estonia', array $overrides = []): string
{
    return json_encode(['dataset' => [
        'id' => 'osm-' . str_replace('/', '-', $region), 'provider' => 'OpenStreetMap contributors', 'title' => 'Named standing waters',
        'kind' => 'waterbody_names', 'licence' => 'ODbL 1.0', 'attribution' => '© OpenStreetMap contributors', 'region' => $region,
        'data_date' => '2026-11-29', 'input_sha256' => str_repeat('a', 64), ...$overrides,
    ]], JSON_THROW_ON_ERROR);
}

function osmName(string $osmId, string $name, float $lon, float $lat, float $areaM2): string
{
    return json_encode(['osm_id' => $osmId, 'name' => $name, 'latitude' => $lat, 'longitude' => $lon, 'area_m2' => $areaM2], JSON_THROW_ON_ERROR);
}

function lakeName(string $sourceId): mixed
{
    return test()->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', $sourceId))->json('data.name');
}

beforeEach(function (): void {
    app(WaterbodyImporter::class)->import([
        osmLake('plain', 26.0, 58.0, 600_000),
        osmLake('merged', 26.1, 58.0, 600_000),
        osmLake('named', 26.2, 58.0, 600_000, 'Vortsjarv'),
    ]);
});

it('names a waterbody after the OSM polygon of a similar size', function (): void {
    $result = app(OsmNamesImporter::class)->import([
        osmHeader(),
        // Two overlapping relations: the one closest in area wins.
        osmName('r1', 'Peipsi-Pihkva järv', 26.005, 58.005, 1_100_000),
        osmName('r2', 'Peipsi järv', 26.005, 58.005, 650_000),
        // A pond inside a merged outline is far smaller: it names nothing.
        osmName('w3', 'Small pond', 26.105, 58.005, 20_000),
    ], str_repeat('b', 64));

    expect($result)->toBe(['dataset' => 'osm-europe-estonia', 'names' => 3, 'waterbodies' => 1])
        ->and(lakeName('plain'))->toBe('Peipsi järv')
        ->and(lakeName('merged'))->toBeNull();
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', 'plain'))
        ->assertJsonPath('data.name_source', 'osm-europe-estonia');
    expect(DB::table('waterbody_names')->value('source_ref'))->toBe('r2');
});

it('keeps the outline source name and lets survey names win over OSM', function (): void {
    app(OsmNamesImporter::class)->import([
        osmHeader(),
        osmName('r1', 'Võrtsjärv', 26.205, 58.005, 600_000),
        osmName('r2', 'OSM name', 26.005, 58.005, 600_000),
    ], str_repeat('b', 64));
    DB::table('bathymetry_datasets')->insert([
        'id' => 'syke-depth-areas', 'provider' => 'SYKE', 'title' => 'Depths', 'kind' => 'measured_depth_zones', 'mode' => 'A',
        'licence' => 'CC BY 4.0', 'attribution' => 'Lähde: SYKE', 'source_srid' => 3067, 'quality' => 'echo_sounding',
        'vertical_reference' => 'reference level', 'input_sha256' => str_repeat('c', 64), 'file_sha256' => str_repeat('d', 64), 'imported_at' => now(),
    ]);
    DB::table('waterbody_names')->insert([
        'waterbody_id' => WaterbodyId::for('hydrolakes-v10', 'plain'), 'dataset_id' => 'syke-depth-areas', 'name' => 'Survey name', 'priority' => 10,
    ]);

    expect(lakeName('named'))->toBe('Vortsjarv')
        ->and(lakeName('plain'))->toBe('Survey name');
});

it('replaces only the re-imported region', function (): void {
    $importer = app(OsmNamesImporter::class);
    $importer->import([osmHeader(), osmName('r1', 'Estonian', 26.005, 58.005, 600_000)], str_repeat('b', 64));
    $importer->import([osmHeader('russia'), osmName('r9', 'Russian', 26.105, 58.005, 600_000)], str_repeat('c', 64));
    $importer->import([osmHeader(), osmName('r1', 'Estonian renamed', 26.005, 58.005, 600_000)], str_repeat('e', 64));

    expect(lakeName('plain'))->toBe('Estonian renamed')
        ->and(lakeName('merged'))->toBe('Russian')
        ->and(DB::table('name_datasets')->count())->toBe(2);
});

it('accepts only ODbL OSM name sets with valid lines', function (array $header, ?string $line): void {
    app(OsmNamesImporter::class)->import(array_filter([osmHeader(overrides: $header), $line]), str_repeat('b', 64));
})->with([
    'other licence' => [['licence' => 'CC BY 4.0'], null],
    'other kind' => [['kind' => 'measured_depth_zones'], null],
    'bad id' => [['id' => 'hydrolakes'], null],
    'bad osm id' => [[], osmName('x1', 'Name', 26.0, 58.0, 1000)],
    'no area' => [[], osmName('w1', 'Name', 26.0, 58.0, 0)],
])->throws(InvalidArgumentException::class);
