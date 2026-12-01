<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\FishDistributionImporter;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use Illuminate\Support\Facades\Http;

/** @return list<array<string,mixed>> */
function geographicBasinFixture(): array
{
    return [
        ['dataset' => ['id' => FishDistributionImporter::SOURCE, 'licence' => 'CC BY 4.0', 'scope' => 'drainage_basin_context_not_waterbody_presence']],
        ['kind' => 'basin', 'id' => 'DNIPRO', 'name' => 'Dnipro', 'realm' => 'Palearctic', 'geometry' => ['type' => 'MultiPolygon', 'coordinates' => [[[[31, 46], [35, 46], [35, 50], [31, 50], [31, 46]]]]]],
        ['kind' => 'species', 'scientific_name' => 'Cottus gobio', 'family' => 'Cottidae', 'basins' => ['DNIPRO']],
        ['kind' => 'species', 'scientific_name' => 'Esox lucius', 'family' => 'Esocidae', 'basins' => ['DNIPRO']],
    ];
}

it('refines Dnipro fish to the Inhulets river list without asserting point presence', function (): void {
    app(FishDistributionImporter::class)->import(geographicBasinFixture(), str_repeat('c', 64));
    app(WaterbodyImporter::class)->import([
        waterbodyLine('geo-inhulets', 33.1, 47.7, ['source' => 'osm-rivers', 'name' => 'Інгулець', 'kind' => 'river', 'country_code' => 'UA']),
    ]);
    Http::fake(['api.gbif.org/*' => Http::response(['endOfRecords' => true, 'results' => []])]);
    $id = WaterbodyId::for('osm-rivers', 'geo-inhulets');
    $response = $this->getJson("/api/v1/waterbodies/{$id}/fish")->assertOk()
        ->assertJsonPath('data.geography.id', 'ua-inhulets')
        ->assertJsonPath('data.geography.scope', 'river_context')
        ->assertJsonCount(0, 'data.species');
    $names = array_column($response->json('data.basin_species'), 'scientific_name');
    expect($names)->toContain('Esox lucius', 'Silurus glanis', 'Carassius gibelio', 'Perca fluviatilis')
        ->not->toContain('Cottus gobio', 'Sander volgensis');
});

it('keeps direct observations even when the river admission list is incomplete', function (): void {
    app(FishDistributionImporter::class)->import(geographicBasinFixture(), str_repeat('c', 64));
    app(WaterbodyImporter::class)->import([
        waterbodyLine('geo-local', 33.1, 47.7, ['source' => 'osm-rivers', 'name' => 'Ингулец', 'kind' => 'river', 'country_code' => 'UA']),
    ]);
    Http::fake(['api.gbif.org/*' => Http::response(['endOfRecords' => true, 'results' => [[
        'key' => 123, 'species' => 'Cottus gobio', 'decimalLatitude' => 47.702, 'decimalLongitude' => 33.102,
        'license' => 'https://creativecommons.org/licenses/by/4.0/', 'basisOfRecord' => 'HUMAN_OBSERVATION',
    ]]])]);
    $id = WaterbodyId::for('osm-rivers', 'geo-local');
    $response = $this->getJson("/api/v1/waterbodies/{$id}/fish")->assertOk();
    expect(array_column($response->json('data.species'), 'scientific_name'))->toContain('Cottus gobio');
});

it('intersects country and basin lists and does not match river-name substrings', function (): void {
    $lists = app(App\Modules\Waterbody\Infrastructure\Biology\FishGeographyLists::class);
    $rows = [['scientific_name' => 'Sander volgensis', 'evidence' => []], ['scientific_name' => 'Rutilus rutilus', 'evidence' => []]];
    $finland = $lists->candidates($rows, 'FI', 'river', null, 61, 24);
    expect(array_column($finland['species'], 'scientific_name'))->toBe(['Rutilus rutilus']);
    $inhul = $lists->candidates([], 'UA', 'river', 'Інгул', 47.7, 33.1);
    $inhulets = $lists->candidates([], 'UA', 'river', 'Інгулець', 47.7, 33.1);
    expect($inhul['geography']['id'])->toBe('ua-inhul')
        ->and($inhulets['geography']['id'])->toBe('ua-inhulets');
    $pond = $lists->candidates($rows, 'UA', 'lake', 'Інгулець', 47.7, 33.1);
    expect($pond['geography']['scope'])->toBe('country_and_basin_context');
    $otherCountry = $lists->candidates($rows, 'FI', 'river', 'Інгулець', 61, 24);
    expect($otherCountry['geography']['scope'])->toBe('country_and_basin_context');
    $unknown = $lists->candidates($rows, '', 'river', 'Інгулець', 47.7, 33.1);
    expect($unknown['species'])->toBe([]);
});
