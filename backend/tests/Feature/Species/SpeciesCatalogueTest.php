<?php

declare(strict_types=1);

use App\Modules\Species\Application\CatalogueImporter;
use App\Modules\Species\Domain\CanonicalJson;
use App\Shared\Contracts\Species\SpeciesCatalogue;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Facades\Route;
use Tests\Support\SpeciesSnapshotFixture;

beforeEach(function (): void {
    DB::table('data_providers')->where('id', 'species-taxonomy-catalogue-v1')->update(['enabled' => true]);
});

function publishSpeciesFixture(SpeciesSnapshotFixture $fixture): array
{
    $importer = app(CatalogueImporter::class);
    return $importer->publish($importer->prepare($fixture->source, $fixture->sourceSha(), $fixture->report, $fixture->reportSha()));
}

it('reports a missing initial catalogue honestly and serves public pinned pages with reproducible Unicode digest', function (): void {
    $this->getJson('/api/v1/species/catalog')->assertServiceUnavailable();
    $fixture = SpeciesSnapshotFixture::create(503);
    $before = $fixture->sourceSha();
    $result = publishSpeciesFixture($fixture);
    $metadata = $this->getJson('/api/v1/species/catalog')->assertOk()->assertJsonPath('data.count', 503)->assertJsonPath('data.scope', 'taxonomy_name_aliases_only')->json('data');
    expect($metadata['version'])->toBe($result['version'])->and($metadata['canonical_bytes'])->toBeGreaterThan($metadata['canonical_gzip_bytes'])->and($fixture->sourceSha())->toBe($before);
    $all = [];
    $after = null;
    $pages = 0;
    do {
        $page = $this->getJson('/api/v1/species?version=' . $metadata['version'] . ($after === null ? '' : '&after=' . $after))->assertOk()->assertJsonPath('meta.version', $metadata['version'])->assertJsonPath('meta.count', 503)->json();
        expect(count($page['data']))->toBeLessThanOrEqual(500);
        array_push($all, ...$page['data']);
        $after = $page['meta']['next_after'];
        $pages++;
    } while ($after !== null);
    expect($pages)->toBe(2)->and(count($all))->toBe(503);
    $ids = array_column($all, 'id');
    $sorted = $ids;
    sort($sorted, SORT_STRING);
    expect($ids)->toBe($sorted);
    $lines = implode('', array_map(static fn(array $row): string => CanonicalJson::encode($row) . "\n", $all));
    expect(hash('sha256', $lines))->toBe($metadata['content_sha256'])->and(strlen($lines))->toBe($metadata['canonical_bytes']);
    $id = $ids[0];
    $this->getJson('/api/v1/species/' . $id . '?version=' . $metadata['version'])->assertOk()->assertJsonPath('meta.version', $metadata['version'])->assertJsonMissingPath('data.biological_traits')->assertJsonMissingPath('data.environment');
    expect(app(SpeciesCatalogue::class)->find($id)?->id)->toBe($id);
    $this->getJson('/api/v1/species')->assertUnprocessable();
    $this->getJson('/api/v1/species?version=' . str_repeat('f', 64))->assertNotFound();
    $this->getJson('/api/v1/species?version=' . $metadata['version'] . '&after=invalid')->assertUnprocessable();
});

it('keeps old pages pinned across atomic publication and makes exact replay a no-op', function (): void {
    $first = SpeciesSnapshotFixture::create();
    $a = publishSpeciesFixture($first);
    $second = SpeciesSnapshotFixture::create(2, static function (array $raw): array {
        $raw['common_names'][0]['name'] = 'Updated alias';
        return $raw;
    });
    $b = publishSpeciesFixture($second);
    expect($a['version'])->not->toBe($b['version']);
    $this->getJson('/api/v1/species/catalog')->assertJsonPath('data.version', $b['version']);
    $old = $this->getJson('/api/v1/species?version=' . $a['version'])->assertOk()->json('data');
    expect(json_encode($old))->not->toContain('Updated alias');
    expect(publishSpeciesFixture($first)['replayed'])->toBeTrue();
    $this->getJson('/api/v1/species/catalog')->assertJsonPath('data.version', $b['version']);
    expect(DB::table('fish_species')->count())->toBe(2)->and(DB::table('species_catalogue_releases')->count())->toBe(2);
});

it('never replaces the active release on invalid input or a changed normalized stage', function (string $tamperMode): void {
    $fixture = SpeciesSnapshotFixture::create();
    $active = publishSpeciesFixture($fixture);
    $bad = SpeciesSnapshotFixture::create(1, static function (array $raw): array {
        $raw['common_names'][0]['source_ids'] = ['foreign'];
        return $raw;
    });
    expect(fn() => publishSpeciesFixture($bad))->toThrow(InvalidArgumentException::class);
    $new = SpeciesSnapshotFixture::create(253);
    $importer = app(CatalogueImporter::class);
    $stage = $importer->prepare($new->source, $new->sourceSha(), $new->report, $new->reportSha());
    $tamper = new PDO('sqlite:' . $stage->path);
    $payload = json_decode($tamper->query('SELECT payload FROM entries ORDER BY id DESC LIMIT 1')->fetchColumn(), true);
    $payload['scientific_name'] = 'Tampered';
    $tamper->exec('UPDATE entries SET ' . ($tamperMode === 'column' ? 'scientific_name=' . $tamper->quote('Tampered') : 'payload=' . $tamper->quote(CanonicalJson::encode($payload))) . ' WHERE id=' . $tamper->quote($payload['id']));
    expect(fn() => $importer->publish($stage))->toThrow(LogicException::class);
    $this->getJson('/api/v1/species/catalog')->assertJsonPath('data.version', $active['version']);
    expect(DB::table('species_catalogue_releases')->count())->toBe(1)->and(DB::table('fish_species')->count())->toBe(2);
})->with(['payload','column']);

it('prohibits mutation and appending to a sealed release at the database boundary', function (): void {
    $fixture = SpeciesSnapshotFixture::create(1);
    $published = publishSpeciesFixture($fixture);
    $row = DB::table('species_catalogue_entries')->first();
    foreach (['update','append','delete'] as $mutation) {
        try {
            DB::transaction(function () use ($mutation, $published, $row): void {
                if ($mutation === 'update') {
                    DB::table('species_catalogue_entries')->where('version', $published['version'])->update(['scientific_name' => 'Changed']);
                } elseif ($mutation === 'delete') {
                    DB::table('species_catalogue_releases')->where('version', $published['version'])->delete();
                } else {
                    DB::table('species_catalogue_entries')->insert(['version' => $published['version'],'id' => $row->id,'scientific_name' => 'Other','canonical_json' => $row->canonical_json]);
                }
            });
            $this->fail('Sealed catalogue mutation was accepted.');
        } catch (Illuminate\Database\QueryException $e) {
            expect($e->getCode())->not->toBe(0);
        }
    }
});

it('permits a complete initial catalogue burst without stacking the ordinary API limiter', function (): void {
    $limiter = RateLimiter::limiter('species-catalog');
    $limit = $limiter(Illuminate\Http\Request::create('/api/v1/species/catalog'));
    expect($limit->maxAttempts)->toBeGreaterThanOrEqual((int) ceil(37895 / 500) + 1);
    foreach (Route::getRoutes() as $route) {
        if (str_starts_with($route->uri(), 'api/v1/species')) {
            expect($route->gatherMiddleware())->toContain('throttle:species-catalog');
            expect(app('router')->gatherRouteMiddleware($route))->not->toContain(Illuminate\Routing\Middleware\ThrottleRequests::class . ':api');
        }
    }
});


it('honors the dedicated disabled taxonomy source without enabling biological capabilities', function (): void {
    $fixture = SpeciesSnapshotFixture::create(1);
    $release = publishSpeciesFixture($fixture);
    $id = DB::table('fish_species')->value('id');
    DB::table('data_providers')->where('id', 'species-taxonomy-catalogue-v1')->update(['enabled' => false]);
    $this->getJson('/api/v1/species/catalog')->assertServiceUnavailable();
    $this->getJson('/api/v1/species?version=' . $release['version'])->assertServiceUnavailable();
    $this->getJson('/api/v1/species/' . $id)->assertServiceUnavailable();
    $provider = DB::table('data_providers')->where('id', 'species-taxonomy-catalogue-v1')->first();
    expect(json_decode($provider->capabilities, true))->toBe(['taxonomy','name_aliases']);
});

it('validates an explicit dry run without PostgreSQL writes or provider activation', function (): void {
    $fixture = SpeciesSnapshotFixture::create(1);
    $queries = [];
    DB::listen(function (Illuminate\Database\Events\QueryExecuted $query) use (&$queries): void {
        $queries[] = $query->sql;
    });
    $this->artisan('species:import', ['path' => $fixture->source,'--sha256' => $fixture->sourceSha(),'--report' => $fixture->report,'--report-sha256' => $fixture->reportSha(),'--dry-run' => true])->assertSuccessful();
    expect($queries)->toBe([]);
    expect(DB::table('species_catalogue_releases')->count())->toBe(0);
});

it('compresses only requested successful catalogue JSON and preserves canonical content', function (): void {
    $fixture = SpeciesSnapshotFixture::create(2);
    $release = publishSpeciesFixture($fixture);
    $url = '/api/v1/species?version=' . $release['version'];
    $identity = $this->getJson($url)->assertOk()->assertHeaderMissing('Content-Encoding');
    $gzip = $this->getJson($url, ['Accept-Encoding' => 'gzip'])->assertOk()->assertHeader('Content-Encoding', 'gzip');
    $body = gzdecode($gzip->getContent());
    expect($body)->toBe($identity->getContent())->and((int) $gzip->headers->get('Content-Length'))->toBe(strlen($gzip->getContent()));
    expect($gzip->headers->get('Vary'))->toContain('Accept-Encoding');
    $rows = json_decode($body, true, flags: JSON_THROW_ON_ERROR)['data'];
    $lines = implode('', array_map(static fn(array $row): string => CanonicalJson::encode($row) . "\n", $rows));
    expect(hash('sha256', $lines))->toBe($release['version']);
    foreach (['identity','gzip;q=0','*;q=1,gzip;q=0'] as $encoding) {
        $this->getJson($url, ['Accept-Encoding' => $encoding])->assertOk()->assertHeaderMissing('Content-Encoding');
    }
    $this->getJson('/api/v1/species?version=' . str_repeat('f', 64), ['Accept-Encoding' => 'gzip'])->assertNotFound()->assertHeaderMissing('Content-Encoding');
    $this->getJson('/api/v1/profile', ['Accept-Encoding' => 'gzip'])->assertUnauthorized()->assertHeaderMissing('Content-Encoding');
});
