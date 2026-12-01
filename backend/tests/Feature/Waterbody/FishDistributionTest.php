<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\FishDistributionImporter;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;

/** @return list<array<string,mixed>> */
function fishBasinFixture(): array
{
    $polygon = static fn(float $x): array => ['type' => 'MultiPolygon', 'coordinates' => [[[[$x, 60], [$x + 1, 60], [$x + 1, 62], [$x, 62], [$x, 60]]]]];

    return [
        ['dataset' => ['id' => FishDistributionImporter::SOURCE, 'licence' => 'CC BY 4.0', 'scope' => 'drainage_basin_context_not_waterbody_presence']],
        ['kind' => 'basin', 'id' => 'A', 'name' => 'Basin A', 'realm' => 'Palearctic', 'geometry' => $polygon(24)],
        ['kind' => 'basin', 'id' => 'B', 'name' => 'Basin B', 'realm' => 'Palearctic', 'geometry' => $polygon(26)],
        ['kind' => 'species', 'scientific_name' => 'Rutilus rutilus', 'biological_species_id' => '75bbd710-fd58-4cae-a334-89a8703d3704', 'family' => 'Leuciscidae', 'references' => 'source reference', 'basins' => ['A']],
        ['kind' => 'species', 'scientific_name' => 'Lota lota', 'biological_species_id' => null, 'family' => 'Lotidae', 'basins' => ['B']],
    ];
}

it('imports idempotently and separates basin context from actual waterbody evidence', function (): void {
    $importer = app(FishDistributionImporter::class);
    expect($importer->import(fishBasinFixture(), str_repeat('a', 64)))->toBe(['basins' => 2, 'species' => 2, 'links' => 2]);
    $importer->import(fishBasinFixture(), str_repeat('a', 64));
    expect(DB::table('fish_distribution_links')->count())->toBe(2);
    app(WaterbodyImporter::class)->import([waterbodyLine('basin-a', 24.2, 61), waterbodyLine('basin-b', 26.2, 61), waterbodyLine('basin-outside', 28.2, 61)]);
    Http::fake(['api.gbif.org/*' => Http::response(['endOfRecords' => true, 'results' => []])]);
    $a = WaterbodyId::for('hydrolakes-v10', 'basin-a');
    $b = WaterbodyId::for('hydrolakes-v10', 'basin-b');
    $this->getJson('/api/v1/waterbodies/' . $a . '/fish')->assertOk()
        ->assertJsonPath('data.status', 'unknown')->assertJsonCount(0, 'data.species')
        ->assertJsonPath('data.basin.name', 'Basin A')->assertJsonCount(1, 'data.basin_species')
        ->assertJsonPath('data.basin_species.0.scientific_name', 'Rutilus rutilus')
        ->assertJsonPath('data.basin_species.0.biological_species_id', '75bbd710-fd58-4cae-a334-89a8703d3704')
        ->assertJsonPath('data.basin_species.0.presence_scope', 'basin_context');
    $this->getJson('/api/v1/waterbodies/' . $b . '/fish')->assertOk()->assertJsonPath('data.basin_species.0.scientific_name', 'Lota lota');
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', 'basin-outside') . '/fish')
        ->assertOk()->assertJsonCount(0, 'data.basin_species')->assertJsonPath('data.basin_reason', 'outside_coverage');
    DB::table('data_providers')->where('id', FishDistributionImporter::SOURCE)->update(['enabled' => false]);
    $this->getJson('/api/v1/waterbodies/' . $a . '/fish')->assertOk()->assertJsonCount(0, 'data.basin_species')->assertJsonPath('data.basin_reason', 'provider_disabled');
});

it('rolls back an invalid replacement and never chooses arbitrarily between overlapping basins', function (): void {
    $importer = app(FishDistributionImporter::class);
    $importer->import(fishBasinFixture(), str_repeat('a', 64));
    $invalid = fishBasinFixture();
    $invalid[] = ['kind' => 'unknown'];
    expect(fn() => $importer->import($invalid, str_repeat('b', 64)))->toThrow(InvalidArgumentException::class);
    expect(DB::table('fish_distribution_datasets')->value('file_sha256'))->toBe(str_repeat('a', 64));
    expect(DB::table('fish_distribution_links')->count())->toBe(2);
    $overlap = fishBasinFixture();
    $overlap[2]['geometry'] = $overlap[1]['geometry'];
    $importer->import($overlap, str_repeat('c', 64));
    app(WaterbodyImporter::class)->import([waterbodyLine('overlap', 24.2, 61)]);
    Http::fake(['api.gbif.org/*' => Http::response(['endOfRecords' => true, 'results' => []])]);
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', 'overlap') . '/fish')
        ->assertOk()->assertJsonCount(0, 'data.basin_species')->assertJsonPath('data.basin_reason', 'ambiguous_basin');
});


it('uses basin fish for a mapped river section without claiming local presence', function (): void {
    app(FishDistributionImporter::class)->import(fishBasinFixture(), str_repeat('a', 64));
    app(WaterbodyImporter::class)->import([
        waterbodyLine('river-a', 24.2, 61, [
            'source' => 'osm-rivers', 'kind' => 'river',
            'depth_avg_m' => null, 'depth_avg_status' => null,
            'volume_m3' => null, 'volume_status' => null,
        ]),
    ]);
    Http::fake(['api.gbif.org/*' => Http::response(['endOfRecords' => true, 'results' => []])]);
    $id = WaterbodyId::for('osm-rivers', 'river-a');
    $this->getJson('/api/v1/waterbodies/' . $id . '/fish')->assertOk()
        ->assertJsonPath('data.basin.name', 'Basin A')
        ->assertJsonPath('data.status', 'unknown')
        ->assertJsonCount(0, 'data.species')
        ->assertJsonPath('data.basin_species.0.scientific_name', 'Rutilus rutilus');
});
