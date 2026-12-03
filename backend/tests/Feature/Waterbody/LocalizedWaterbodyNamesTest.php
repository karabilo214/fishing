<?php

declare(strict_types=1);
use App\Modules\Waterbody\Application\OsmNamesImporter;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use Illuminate\Support\Facades\DB;

function localizedNameHeader(): string
{
    return json_encode(['dataset' => ['id' => 'osm-test-region','provider' => 'OpenStreetMap contributors','title' => 'Synthetic names','kind' => 'waterbody_names','licence' => 'ODbL 1.0','attribution' => '© OpenStreetMap contributors','region' => 'test-region','data_date' => '2026-12-03','input_sha256' => str_repeat('a', 64)]], JSON_THROW_ON_ERROR);
}
function localizedNameLake(array $extra = []): string
{
    return json_encode(['type' => 'Feature','geometry' => ['type' => 'Polygon','coordinates' => [[[26,58],[26.01,58],[26.01,58.01],[26,58.01],[26,58]]]],'properties' => ['source' => 'hydrolakes-v10','source_id' => 'localized-test','name' => 'Hydro Original','country_code' => 'EE','kind' => 'lake','area_m2' => 650000,'volume_m3' => null,'volume_status' => null,'depth_avg_m' => null,'depth_avg_status' => null,...$extra]], JSON_THROW_ON_ERROR);
}
beforeEach(function (): void {
    app(WaterbodyImporter::class)->import([localizedNameLake()]);
    $this->lake = WaterbodyId::for('hydrolakes-v10', 'localized-test');
    $this->nameFixture = json_decode(file_get_contents(base_path('tests/Fixtures/waterbody-localized-names.json')), true, flags: JSON_THROW_ON_ERROR);
});
it('preserves source aliases through Python export fixture import and all public read endpoints without rewriting original', function (): void {
    app(OsmNamesImporter::class)->import([localizedNameHeader(),json_encode($this->nameFixture, JSON_THROW_ON_ERROR)], str_repeat('b', 64));
    $response = $this->getJson('/api/v1/waterbodies/' . $this->lake)->assertOk()->assertJsonPath('data.name', 'Hydro Original')->assertJsonPath('data.names.ru', 'Тестовое озеро')->assertJsonPath('data.names.uk', 'Тестове озеро')->assertJsonPath('data.names.en', 'Test Lake')->assertJsonPath('data.names.de', 'Testsee')->assertJsonPath('data.name_sources.ru.id', 'osm-test-region')->assertJsonPath('data.name_sources.ru.record', 'r100')->assertJsonPath('data.name_sources.ru.licence', 'ODbL 1.0')->assertJsonPath('data.name_sources.ru.attribution', '© OpenStreetMap contributors');
    $this->getJson('/api/v1/waterbodies/nearby?lat=58.005&lon=26.005')->assertOk()->assertJsonPath('data.0.names.ru', 'Тестовое озеро');
    expect(DB::table('waterbodies')->where('id', $this->lake)->value('name'))->toBe('Hydro Original');
    expect($response->json('data.name_source'))->toBe('hydrolakes-v10');
});
it('supports legacy English-only records and returns null instead of translating missing languages', function (): void {
    $legacy = $this->nameFixture;
    unset($legacy['names']);
    app(OsmNamesImporter::class)->import([localizedNameHeader(),json_encode($legacy, JSON_THROW_ON_ERROR)], str_repeat('b', 64));
    $this->getJson('/api/v1/waterbodies/' . $this->lake)->assertOk()->assertJsonPath('data.names.en', 'Test Lake')->assertJsonPath('data.names.ru', null)->assertJsonPath('data.name_sources.ru', null)->assertJsonPath('data.name', 'Hydro Original');
    unset($legacy['name_en']);
    app(OsmNamesImporter::class)->import([localizedNameHeader(),json_encode($legacy, JSON_THROW_ON_ERROR)], str_repeat('c', 64));
    expect(DB::table('waterbody_localized_names')->count())->toBe(0);
});
it('retains localized-only source records without inventing an original name', function (): void {
    $record = $this->nameFixture;
    $record['name'] = null;
    unset($record['name_en']);
    $record['names'] = ['ru' => 'Только исходное имя'];
    app(OsmNamesImporter::class)->import([localizedNameHeader(),json_encode($record, JSON_THROW_ON_ERROR)], str_repeat('b', 64));
    $this->getJson('/api/v1/waterbodies/' . $this->lake)->assertOk()->assertJsonPath('data.names.ru', 'Только исходное имя')->assertJsonPath('data.name', 'Hydro Original');
});
it('rejects conflicting unsupported and invalid aliases atomically', function (): void {
    app(OsmNamesImporter::class)->import([localizedNameHeader(),json_encode($this->nameFixture, JSON_THROW_ON_ERROR)], str_repeat('b', 64));
    foreach ([['en' => 'Different'],['fr' => 'Unsupported'],['ru' => ' '],['ru' => 42]] as $names) {
        $invalid = $this->nameFixture;
        $invalid['names'] = $names;
        expect(fn() => app(OsmNamesImporter::class)->import([localizedNameHeader(),json_encode($invalid, JSON_THROW_ON_ERROR)], str_repeat('c', 64)))->toThrow(InvalidArgumentException::class);
        expect(DB::table('waterbody_localized_names')->where('language', 'ru')->value('name'))->toBe('Тестовое озеро');
    }
});
it('imports explicit source geometry aliases with rights and clears only that source on legacy replay', function (): void {
    app(WaterbodyImporter::class)->import([localizedNameLake(['names' => ['ru' => 'Исходное имя контура'],'name_provenance' => ['licence' => 'CC BY 4.0','attribution' => 'Synthetic source credit']])]);
    $this->getJson('/api/v1/waterbodies/' . $this->lake)->assertOk()->assertJsonPath('data.names.ru', 'Исходное имя контура')->assertJsonPath('data.name_sources.ru.id', 'hydrolakes-v10')->assertJsonPath('data.name_sources.ru.record', 'localized-test');
    expect(fn() => app(WaterbodyImporter::class)->import([localizedNameLake(['names' => ['ru' => 'Missing rights']])]))->toThrow(InvalidArgumentException::class);
    app(WaterbodyImporter::class)->import([localizedNameLake()]);
    expect(DB::table('waterbody_localized_names')->count())->toBe(0);
});
