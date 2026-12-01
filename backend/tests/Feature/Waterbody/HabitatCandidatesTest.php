<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\FishDistributionImporter;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use App\Modules\Waterbody\Infrastructure\Biology\FishHabitatProfiles;
use Illuminate\Support\Facades\Http;

it('does not recommend basin mullet or river-only zander for a standing inland pond', function (): void {
    $fixture = fishBasinFixture();
    foreach (['Mugil cephalus' => 'Mugilidae', 'Sander volgensis' => 'Percidae', 'Cyprinus carpio' => 'Cyprinidae'] as $name => $family) {
        $fixture[] = ['kind' => 'species', 'scientific_name' => $name, 'family' => $family, 'basins' => ['A']];
    }
    app(FishDistributionImporter::class)->import($fixture, str_repeat('a', 64));
    app(WaterbodyImporter::class)->import([waterbodyLine('synthetic-pond', 24.2, 61, ['country_code' => 'UA'])]);
    Http::fake(['api.gbif.org/*' => Http::response(['endOfRecords' => true, 'results' => []])]);
    $id = WaterbodyId::for('hydrolakes-v10', 'synthetic-pond');
    $response = $this->getJson("/api/v1/waterbodies/{$id}/fish")->assertOk()
        ->assertJsonPath('data.basin_policy', App\Modules\Waterbody\Infrastructure\Biology\FishGeographyLists::POLICY)
        ->assertJsonPath('data.basin_excluded_count', 2);
    $names = array_column($response->json('data.basin_species'), 'scientific_name');
    expect($names)->toContain('Rutilus rutilus', 'Cyprinus carpio')
        ->not->toContain('Mugil cephalus', 'Sander volgensis');
});

it('uses habitat evidence instead of a list of manually banned fish', function (): void {
    $habitats = app(FishHabitatProfiles::class);
    expect($habitats->exclusionReason('Mugil cephalus', 'lake'))->toBe('local_population_confirmation_required')
        ->and($habitats->exclusionReason('Chelon auratus', 'river'))->toBe('local_population_confirmation_required')
        ->and($habitats->exclusionReason('Sander volgensis', 'lake'))->toBe('standing_water_habitat_unconfirmed')
        ->and($habitats->exclusionReason('Sander volgensis', 'river'))->toBeNull()
        ->and($habitats->exclusionReason('Cyprinus carpio', 'lake'))->toBeNull()
        ->and($habitats->exclusionReason('Carassius gibelio', 'lake'))->toBeNull()
        ->and($habitats->exclusionReason('Unresolved species', 'lake'))->toBe('freshwater_habitat_unconfirmed');
});

it('does not treat a migration label as a ban on a non-marine freshwater perch', function (): void {
    $habitats = app(FishHabitatProfiles::class);
    expect($habitats->exclusionReason('Perca fluviatilis', 'river'))->toBeNull()
        ->and($habitats->exclusionReason('Perca fluviatilis', 'lake'))->toBeNull()
        ->and($habitats->exclusionReason('Mugil cephalus', 'lake'))->toBe('local_population_confirmation_required');
});
