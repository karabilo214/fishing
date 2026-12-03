<?php

declare(strict_types=1);

require_once __DIR__ . '/helpers.php';

use App\Modules\Admin\Domain\Enums\AdminRole;
use App\Modules\Catalogues\Domain\CatalogueJson;
use App\Modules\Species\Application\CatalogueImporter;
use App\Shared\Contracts\CatalogueAdmin\CatalogueAdministration;
use App\Shared\Contracts\Species\SpeciesCatalogue;
use Illuminate\Support\Facades\DB;
use Tests\Support\SpeciesSnapshotFixture;

function catalogueSource(): array
{
    DB::table('data_providers')->where('id', 'species-taxonomy-catalogue-v1')->update(['enabled' => true]);
    $fixture = SpeciesSnapshotFixture::create();
    $importer = app(CatalogueImporter::class);
    $release = $importer->publish($importer->prepare($fixture->source, $fixture->sourceSha(), $fixture->report, $fixture->reportSha()));
    $id = DB::table('fish_species')->orderBy('id')->value('id');
    return [$release['version'],$id];
}
function editorialPayload(string $name = 'Edited Δ'): array
{
    return ['names' => ['en' => [$name],'de' => null,'ru' => [],'uk' => null],'notes' => ['en' => 'Editorial explanation','de' => null,'ru' => null,'uk' => null]];
}
function editorialDraft(object $test, string $source, string $id, ?string $base = null, string $name = 'Edited Δ'): array
{
    return $test->postJson('/admin-api/v1/catalogues/species/' . $id . '/drafts', ['source_version' => $source,'base_active_version' => $base,'payload' => editorialPayload($name),'reason' => 'Reviewed names'])->assertCreated()->json('data');
}
function publishEditorial(object $test, array $draft): array
{
    return $test->postJson('/admin-api/v1/catalogues/drafts/' . $draft['id'] . '/publish', ['base_version' => $draft['version'],'base_active_version' => $draft['base_active_version'],'reviewed' => true,'reason' => 'Publish reviewed content'])->assertOk()->json('data');
}

it('grants catalogue permissions only to super admins and data managers', function (AdminRole $role, bool $allowed): void {
    adminSignIn($this, makeAdmin([$role]))->assertOk();
    $response = $this->getJson('/admin-api/v1/catalogues/metadata');
    $allowed ? $response->assertOk() : $response->assertForbidden();
    $response = $this->postJson('/admin-api/v1/catalogues/tackle-categories/drafts', []);
    $allowed ? $response->assertUnprocessable() : $response->assertForbidden();
})->with(array_map(static fn(AdminRole $role): array => [$role,in_array($role, [AdminRole::SuperAdmin,AdminRole::DataManager], true)], AdminRole::cases()));

it('publishes explicit immutable editorial snapshots without changing the v1 source and finds curated names', function (): void {
    [$source,$id] = catalogueSource();
    adminSignIn($this, makeAdmin([AdminRole::DataManager]))->assertOk();
    $old = $this->getJson('/api/v1/species/' . $id . '?version=' . $source)->assertOk()->json('data');
    $this->getJson('/api/v1/species/catalog?schema_version=v2')->assertServiceUnavailable();
    $draft = editorialDraft($this, $source, $id);
    $this->getJson('/api/v1/species/catalog?schema_version=v2')->assertServiceUnavailable();
    $first = publishEditorial($this, $draft);
    $version = $first['published_version'];
    $meta = $this->getJson('/api/v1/species/catalog?schema_version=v2')->assertOk()->assertJsonPath('data.source_version', $source)->json('data');
    $page = $this->getJson('/api/v1/species?schema_version=v2&version=' . $version)->assertOk()->json('data');
    $lines = implode('', array_map(static fn(array $entry): string => CatalogueJson::encode($entry) . "\n", $page));
    expect(hash('sha256', $lines))->toBe($version)->and(strlen($lines))->toBe($meta['canonical_bytes']);
    $curated = $this->getJson('/api/v1/species/' . $id . '?schema_version=v2')->assertOk()->json('data');
    expect($curated['editorial']['names']['en'])->toBe(['Edited Δ'])->and($curated['editorial']['names']['ru'])->toBe([])->and($curated['aliases'])->toBe($old['aliases'])->and($curated['source_records'])->toBe($old['source_records']);
    $this->getJson('/api/v1/species/' . $id)->assertExactJson(['data' => $old,'meta' => ['version' => $source,'content_sha256' => $source]]);
    $this->getJson('/admin-api/v1/catalogues/species?q=' . urlencode('Edited Δ'))->assertOk()->assertJsonPath('data.0.id', $id)->assertHeader('Cache-Control', 'no-store, private');
    expect(app(SpeciesCatalogue::class)->currentVersion())->toBe($version);
    $audits = DB::table('audit_logs')->count();
    publishEditorial($this, $draft);
    expect(DB::table('catalogue_publications')->count())->toBe(1)->and(DB::table('audit_logs')->count())->toBe($audits);
    $new = publishEditorial($this, editorialDraft($this, $source, $id, $version, 'New name'));
    expect($new['published_version'])->not->toBe($version);
    $this->getJson('/api/v1/species/' . $id . '?schema_version=v2&version=' . $version)->assertJsonPath('data.editorial.names.en.0', 'Edited Δ');
    publishEditorial($this, $draft);
    $this->getJson('/api/v1/species/catalog?schema_version=v2')->assertJsonPath('data.version', $new['published_version']);
    $this->getJson('/admin-api/v1/catalogues/species?after=invalid')->assertUnprocessable();
    DB::table('data_providers')->where('id', 'species-taxonomy-catalogue-v1')->update(['enabled' => false]);
    $this->getJson('/api/v1/species/catalog?schema_version=v2')->assertServiceUnavailable();
    expect(fn() => app(SpeciesCatalogue::class)->currentVersion())->toThrow(App\Shared\Exceptions\ApiException::class);
});

it('rejects stale drafts and invalid immutable source modifications before publishing', function (): void {
    [$source,$id] = catalogueSource();
    adminSignIn($this, makeAdmin())->assertOk();
    $a = editorialDraft($this, $source, $id);
    $b = editorialDraft($this, $source, $id);
    publishEditorial($this, $a);
    $this->postJson('/admin-api/v1/catalogues/drafts/' . $b['id'] . '/publish', ['base_version' => 1,'base_active_version' => null,'reviewed' => true,'reason' => 'Publish stale draft'])->assertConflict();
    $this->patchJson('/admin-api/v1/catalogues/drafts/' . $b['id'], ['base_version' => 2,'payload' => editorialPayload(),'reason' => 'Stale edit'])->assertConflict();
    $payload = editorialPayload();
    $payload['scientific_name'] = 'Fake';
    $this->patchJson('/admin-api/v1/catalogues/drafts/' . $b['id'], ['base_version' => 1,'payload' => $payload,'reason' => 'Invalid scientific modification'])->assertUnprocessable();
    $this->postJson('/admin-api/v1/catalogues/drafts/' . $b['id'] . '/publish', ['base_version' => 1,'base_active_version' => null,'reviewed' => false,'reason' => 'Not reviewed'])->assertUnprocessable();
    expect(DB::table('catalogue_publications')->count())->toBe(1);
});

it('publishes stable category labels and order separately from the old categories contract', function (): void {
    adminSignIn($this, makeAdmin())->assertOk();
    $old = $this->getJson('/api/v1/tackle/categories')->assertOk()->json();
    $current = $this->getJson('/admin-api/v1/catalogues/tackle-categories')->assertOk()->json('data');
    $categories = $current['categories'];
    $categories[0]['labels']['ru'] = 'Редакционная удочка';
    $categories[0]['position'] = 6;
    $categories[6]['position'] = 0;
    $draft = $this->postJson('/admin-api/v1/catalogues/tackle-categories/drafts', ['base_active_version' => null,'payload' => ['categories' => $categories],'reason' => 'Reviewed translations'])->assertCreated()->json('data');
    $this->getJson('/api/v1/tackle/category-catalog')->assertJsonPath('data.version', null);
    $published = publishEditorial($this, $draft);
    $this->getJson('/api/v1/tackle/category-catalog')->assertOk()->assertJsonPath('data.version', $published['published_version'])->assertJsonPath('data.categories.6.labels.ru', 'Редакционная удочка');
    $this->getJson('/api/v1/tackle/categories')->assertExactJson($old);
    $categories[0]['id'] = 'new_code';
    $this->postJson('/admin-api/v1/catalogues/tackle-categories/drafts', ['base_active_version' => $published['published_version'],'payload' => ['categories' => $categories],'reason' => 'Invalid new code'])->assertUnprocessable();
});

function modelPayload(string $id): array
{
    return ['species_id' => $id,'a' => '0.0100','b' => '3','source_length_unit' => 'cm','source_mass_unit' => 'g','length_type' => 'TL','length_min' => '10','length_max' => '100','context' => ['country_code' => null,'region' => null,'stock_code' => null,'sex' => null,'life_stage' => null,'year_start' => null,'year_end' => null,'method' => null,'sample_size' => null],'citation' => ['text' => 'Reviewed synthetic source','url' => 'https://example.org/source','reference_id' => null,'provider' => null,'snapshot' => null,'record_id' => null,'sha256' => null,'licence' => null,'attribution' => null]];
}

it('keeps model coefficients and units as source strings and publishes reviewed approximate normalization without automatic use', function (): void {
    [$source,$id] = catalogueSource();
    adminSignIn($this, makeAdmin())->assertOk();
    $payload = modelPayload($id);
    $draft = $this->postJson('/admin-api/v1/catalogues/measurement-models/drafts', ['payload' => $payload,'reason' => 'Review model'])->assertCreated()->json('data');
    $this->getJson('/admin-api/v1/catalogues/measurement-models')->assertJsonCount(0, 'data');
    $published = publishEditorial($this, $draft);
    $model = $this->getJson('/admin-api/v1/catalogues/measurement-models')->assertOk()->assertJsonCount(1, 'data')->json('data.0');
    expect($model['id'])->toBe($draft['scope_id'])->and($model['payload']['a'])->toBe('0.0100')->and($model['normalized']['a_kg_m_power'])->toBe('10.0')->and($model['normalized']['length_min_m'])->toBe('0.1')->and($model['automatic_use'])->toBeFalse()->and($model['normalized']['precision'])->toBe('derived_double_approximation');
    $expectedName = app(SpeciesCatalogue::class)->sourceFind($id, $source)?->scientificName;
    expect($model['species_scientific_name'])->toBe($expectedName);
    $this->getJson('/admin-api/v1/catalogues/measurement-models/' . $draft['scope_id'] . '/versions')->assertOk()->assertJsonCount(1, 'data')->assertJsonPath('data.0.species_scientific_name', $expectedName);
    $newSource = SpeciesSnapshotFixture::create(2, static function (array $raw): array {
        $name = $raw['scientific_name'] . 'revised';
        $raw['scientific_name'] = $name;
        foreach ($raw['source_records'] as &$record) {
            $record['scientific_name'] = $name;
            if ($record['accepted_name'] !== null) {
                $record['accepted_name'] = $name;
            }
        }unset($record);
        return $raw;
    });
    $importer = app(CatalogueImporter::class);
    $importer->publish($importer->prepare($newSource->source, $newSource->sourceSha(), $newSource->report, $newSource->reportSha()));
    expect(app(SpeciesCatalogue::class)->sourceFind($id, app(SpeciesCatalogue::class)->currentVersion())?->scientificName)->not->toBe($expectedName);
    $this->getJson('/admin-api/v1/catalogues/measurement-models')->assertOk()->assertJsonPath('data.0.species_scientific_name', $expectedName);
    $payload['b'] = '10000';
    $bad = $this->postJson('/admin-api/v1/catalogues/measurement-models/drafts', ['payload' => $payload,'reason' => 'Review overflow'])->assertCreated()->json('data');
    $this->postJson('/admin-api/v1/catalogues/drafts/' . $bad['id'] . '/publish', ['base_version' => 1,'base_active_version' => null,'reviewed' => true,'reason' => 'Reject overflow'])->assertUnprocessable();
    expect(DB::table('catalogue_publications')->count())->toBe(1);
});

it('does not append or mutate sealed curated rows and rolls back a failed new-base publication', function (): void {
    [$source,$id] = catalogueSource();
    $admin = app(CatalogueAdministration::class);
    $draft = $admin->create('species', $id, $source, null, editorialPayload(), 'Reviewed source')['data'];
    $published = $admin->publish($draft['id'], 1, null, 'Publish reviewed source')['data'];
    $version = $published['published_version'];
    foreach (['append','update','delete'] as $action) {
        try {
            DB::transaction(function () use ($action, $version, $id): void {
                if ($action === 'append') {
                    DB::table('curated_species_overlays')->insert(['version' => $version,'id' => Illuminate\Support\Str::uuid(),'payload' => '{}']);
                } elseif ($action === 'update') {
                    DB::table('curated_species_entries')->where('version', $version)->update(['canonical_json' => '{}']);
                } else {
                    DB::table('catalogue_publications')->where('version', $version)->delete();
                }
            });
            $this->fail('Sealed mutation accepted.');
        } catch (Illuminate\Database\QueryException $e) {
            expect($e->getMessage())->toMatch('/immutable|sealed/');
        }
    }
    $fixture = SpeciesSnapshotFixture::create(2, static function (array $raw): array {
        $raw['common_names'][0]['name'] = 'New base alias';
        return $raw;
    });
    $importer = app(CatalogueImporter::class);
    $next = $importer->publish($importer->prepare($fixture->source, $fixture->sourceSha(), $fixture->report, $fixture->reportSha()));
    $draft = $admin->create('species', $id, $next['version'], $version, editorialPayload(), 'Review new source')['data'];
    try {
        $admin->publish($draft['id'], 1, $version, 'Publish incompatible base');
        $this->fail('Incompatible source base accepted.');
    } catch (App\Shared\Exceptions\ApiException $e) {
        expect($e->status)->toBe(409);
    }
    expect(DB::table('catalogue_heads')->where('key', 'species')->value('version'))->toBe($version)->and(DB::table('catalogue_publications')->count())->toBe(1)->and($admin->draft($draft['id'])['data']['status'])->toBe('draft');
    $this->getJson('/api/v1/species/' . $id . '?version=' . $version)->assertNotFound();
    $this->getJson('/api/v1/species/' . $id . '?schema_version=v2&version=' . $version)->assertOk()->assertJsonPath('data.editorial.names.en.0', 'Edited Δ');
});
