<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;

it('uses the actual outline and rights of each observation instead of a global fish list', function (): void {
    app(WaterbodyImporter::class)->import([waterbodyLine('fish-a', 24.0, 61.0), waterbodyLine('fish-b', 24.1, 61.0)]);
    $a = WaterbodyId::for('hydrolakes-v10', 'fish-a');
    $b = WaterbodyId::for('hydrolakes-v10', 'fish-b');
    Http::fake(['api.gbif.org/*' => Http::response(['endOfRecords' => true, 'results' => [
        ['key' => 123, 'species' => 'Rutilus rutilus', 'decimalLatitude' => 61.002, 'decimalLongitude' => 24.002, 'license' => 'https://creativecommons.org/licenses/by/4.0/legalcode', 'eventDate' => '2023-08-01'],
        ['key' => 124, 'species' => 'Esox lucius', 'decimalLatitude' => 61.002, 'decimalLongitude' => 24.102, 'license' => 'https://creativecommons.org/licenses/by/4.0/legalcode'],
        ['key' => 125, 'species' => 'Perca fluviatilis', 'decimalLatitude' => 61.002, 'decimalLongitude' => 24.002, 'license' => 'https://creativecommons.org/licenses/by-nc/4.0/legalcode'],
    ]])]);
    $this->getJson('/api/v1/waterbodies/' . $a . '/fish')->assertOk()->assertJsonPath('data.species.0.scientific_name', 'Rutilus rutilus')->assertJsonCount(1, 'data.species');
    $this->getJson('/api/v1/waterbodies/' . $b . '/fish')->assertOk()->assertJsonPath('data.species.0.scientific_name', 'Esox lucius')->assertJsonCount(1, 'data.species');
});

it('does not turn empty observations or disabled providers into a claim of no fish', function (): void {
    app(WaterbodyImporter::class)->import([waterbodyLine('fish-empty', 24.0, 61.0)]);
    $id = WaterbodyId::for('hydrolakes-v10', 'fish-empty');
    Http::fake(['api.gbif.org/*' => Http::response(['endOfRecords' => true, 'results' => []])]);
    $this->getJson('/api/v1/waterbodies/' . $id . '/fish')->assertOk()->assertJsonPath('data.status', 'unknown')->assertJsonCount(0, 'data.species');
    DB::table('data_providers')->where('id', 'gbif-occurrences')->update(['enabled' => false]);
    $this->getJson('/api/v1/waterbodies/' . $id . '/fish')->assertOk()->assertJsonPath('data.reason', 'provider_disabled');
    Cache::flush();
});


it('binds a monitoring report to its source identity rather than a repeated lake name', function (): void {
    app(WaterbodyImporter::class)->import([waterbodyLine('12019', 27.8, 64.2), waterbodyLine('different-nuas', 24.0, 61.0)]);
    DB::table('data_providers')->where('id', 'gbif-occurrences')->update(['enabled' => false]);
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', '12019') . '/fish')
        ->assertOk()->assertJsonPath('data.status', 'observed')->assertJsonCount(9, 'data.species');
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', 'different-nuas') . '/fish')
        ->assertOk()->assertJsonPath('data.status', 'unknown')->assertJsonCount(0, 'data.species');
    DB::table('data_providers')->where('id', 'lake-fish-reports')->update(['enabled' => false]);
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', '12019') . '/fish')
        ->assertOk()->assertJsonCount(0, 'data.species');
});
