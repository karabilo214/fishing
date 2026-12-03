<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\OsmNamesImporter;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use Illuminate\Support\Facades\DB;

function aliasOnlyHeader(string $kind = 'waterbody_source_aliases', string $licence = 'ODbL 1.0'): string
{
    return json_encode(['dataset' => ['id' => 'osm-river-aliases-test', 'kind' => $kind, 'provider' => 'OpenStreetMap contributors', 'title' => 'Synthetic explicit aliases', 'licence' => $licence, 'attribution' => '© OpenStreetMap contributors', 'input_sha256' => str_repeat('a', 64)]], JSON_THROW_ON_ERROR);
}

beforeEach(function (): void {
    $feature = ['type' => 'Feature', 'geometry' => ['type' => 'Polygon', 'coordinates' => [[[26,58],[26.01,58],[26.01,58.01],[26,58.01],[26,58]]]], 'properties' => ['source' => 'osm-rivers', 'source_id' => 'w123', 'kind' => 'river', 'name' => 'Original River', 'country_code' => 'FI', 'area_m2' => 650000, 'volume_m3' => null, 'volume_status' => null, 'depth_avg_m' => null, 'depth_avg_status' => null]];
    app(WaterbodyImporter::class)->import([json_encode($feature, JSON_THROW_ON_ERROR)]);
    $feature['properties']['source'] = 'other-source';
    $feature['properties']['kind'] = 'lake';
    app(WaterbodyImporter::class)->import([json_encode($feature, JSON_THROW_ON_ERROR)]);
    $this->beforeBodies = DB::select("SELECT *, encode(ST_AsEWKB(geom), 'hex') AS geometry_bytes FROM waterbodies ORDER BY id");
});

it('matches exact existing source records and changes aliases only with idempotent replay', function (): void {
    $rows = [aliasOnlyHeader(), json_encode(['source' => 'osm-rivers', 'osm_id' => 'w123', 'names' => ['ru' => 'Исходная река']], JSON_THROW_ON_ERROR), json_encode(['source' => 'osm-rivers', 'osm_id' => 'w999', 'names' => ['ru' => 'Unmatched']], JSON_THROW_ON_ERROR)];
    foreach ([1,2] as $_) {
        $result = app(OsmNamesImporter::class)->import($rows, str_repeat('b', 64), aliasesOnly: true);
        expect($result['waterbodies'])->toBe(1);
        expect(DB::table('waterbody_localized_names')->count())->toBe(1);
        expect(DB::select("SELECT *, encode(ST_AsEWKB(geom), 'hex') AS geometry_bytes FROM waterbodies ORDER BY id"))->toEqual($this->beforeBodies);
        expect(DB::table('waterbody_names')->count())->toBe(0);
    }
    expect(DB::table('waterbody_localized_names')->first())->toMatchObject(['source_ref' => 'w123', 'licence' => 'ODbL 1.0', 'attribution' => '© OpenStreetMap contributors']);
});

it('does not rewrite matched original names in standing-water aliases-only mode', function (): void {
    $record = json_decode(file_get_contents(base_path('tests/Fixtures/waterbody-localized-names.json')), true, flags: JSON_THROW_ON_ERROR);
    app(OsmNamesImporter::class)->import([aliasOnlyHeader('waterbody_names'), json_encode($record, JSON_THROW_ON_ERROR)], str_repeat('b', 64), aliasesOnly: true);
    expect(DB::table('waterbody_localized_names')->count())->toBe(4);
    expect(DB::table('waterbody_names')->count())->toBe(0);
    expect(DB::select("SELECT *, encode(ST_AsEWKB(geom), 'hex') AS geometry_bytes FROM waterbodies ORDER BY id"))->toEqual($this->beforeBodies);
});

it('requires source rights and explicit alias-only selection before any committed mutation', function (): void {
    foreach ([[aliasOnlyHeader(), false], [aliasOnlyHeader(licence: 'unknown'), true]] as [$header, $mode]) {
        expect(fn() => app(OsmNamesImporter::class)->import([$header, '{"source":"osm-rivers","osm_id":"w123","names":{"ru":"Река"}}'], str_repeat('b', 64), aliasesOnly: $mode))->toThrow(InvalidArgumentException::class);
        expect(DB::table('name_datasets')->count())->toBe(0);
        expect(DB::table('waterbody_localized_names')->count())->toBe(0);
    }
});

it('offers checksum-pinned command dry-run with no retained dataset or alias mutations', function (): void {
    $path = storage_path('framework/testing-alias-only.ndjson');
    file_put_contents($path, aliasOnlyHeader() . "\n" . '{"source":"osm-rivers","osm_id":"w123","names":{"ru":"Река"}}' . "\n");
    try {
        $args = ['path' => $path, '--sha256' => hash_file('sha256', $path), '--aliases-only' => true];
        $this->artisan('waterbody-names:import', [...$args, '--dry-run' => true])->expectsOutputToContain('DRY RUN (rolled back)')->assertSuccessful();
        expect(DB::table('name_datasets')->count())->toBe(0);
        expect(DB::table('waterbody_localized_names')->count())->toBe(0);
        $this->artisan('waterbody-names:import', $args)->assertSuccessful();
        expect(DB::table('waterbody_localized_names')->count())->toBe(1);
        expect(DB::select("SELECT *, encode(ST_AsEWKB(geom), 'hex') AS geometry_bytes FROM waterbodies ORDER BY id"))->toEqual($this->beforeBodies);
    } finally {
        unlink($path);
    }
});
