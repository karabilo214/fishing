<?php

declare(strict_types=1);

use App\Modules\Species\Domain\CanonicalJson;
use App\Modules\Species\Domain\TaxonomyProjection;
use App\Modules\Species\Infrastructure\Import\ResearchSnapshot;
use Tests\Support\SpeciesSnapshotFixture;

it('matches the shared Unicode and control-character canonical golden digest', function (): void {
    $golden = json_decode(file_get_contents(__DIR__ . '/../../Fixtures/species/canonical-json-v1.json'), true, flags: JSON_THROW_ON_ERROR);
    $lines = implode('', array_map(static fn(array $entry): string => CanonicalJson::encode($entry) . "\n", $golden['entries']));
    expect($lines)->toBe($golden['canonical_json_lines'])->and(hash('sha256', $lines))->toBe($golden['sha256']);
});

it('validates a source readonly and projects taxonomy aliases without biological approval', function (): void {
    $fixture = SpeciesSnapshotFixture::create();
    $before = $fixture->sourceSha();
    $stage = (new ResearchSnapshot(new TaxonomyProjection()))->prepare($fixture->source, $before, $fixture->report, $fixture->reportSha());
    expect($stage->count)->toBe(2)->and($stage->canonicalBytes)->toBeGreaterThan($stage->canonicalGzipBytes)->and($fixture->sourceSha())->toBe($before);
    $json = $stage->database->query('SELECT payload FROM entries LIMIT 1')->fetchColumn();
    $row = json_decode($json, true, flags: JSON_THROW_ON_ERROR);
    expect($row)->not->toHaveKeys(['biological_traits','environment','eligible_for_index','measurement_types','review_status']);
    expect(array_column($row['aliases'], 'language'))->toContain('en', 'de', 'ru', 'uk');
    $fish = array_values(array_filter($row['source_records'], static fn(array $source): bool => $source['provider'] === 'fishbase'))[0];
    expect($fish['rights'])->toBe('metadata_only')->and($fish['license'])->toBeNull()->and($fish['permission_status'])->toBe('confirmed_by_project_owner')->and($fish['source_review_status'])->toBe('requires_review');
});

it('rejects inconsistent identity explicit extinction provenance and alias authority', function (string $case): void {
    $fixture = SpeciesSnapshotFixture::create(1, static function (array $raw) use ($case): array {
        if ($case === 'uuid') {
            $raw['id'] = '00000000-0000-5000-8000-000000000001';
        } elseif ($case === 'extinct') {
            $raw['source_records'][1]['extinct'] = true;
        } elseif ($case === 'provenance') {
            $raw['source_records'][0]['provenance']['sha256'] = 'tampered';
        } elseif ($case === 'alias') {
            $raw['common_names'][0]['source_ids'] = ['foreign:123'];
        } elseif ($case === 'classification') {
            $raw['classification']['family'] = 'Invented';
        } elseif ($case === 'source_id') {
            $raw['source_records'][0]['source_id'] = 'wrong-source';
        } elseif ($case === 'url') {
            $raw['source_records'][0]['provenance']['asset_url'] = 'https://localhost/private';
        } elseif ($case === 'permission') {
            unset($raw['source_records'][1]['usage_authorization']);
        }
        return $raw;
    });
    expect(fn() => (new ResearchSnapshot(new TaxonomyProjection()))->prepare($fixture->source, $fixture->sourceSha(), $fixture->report, $fixture->reportSha()))->toThrow(InvalidArgumentException::class);
})->with(['uuid','extinct','provenance','alias','classification','source_id','url','permission']);

it('rejects file pins report mismatches and canonical source payload tampering', function (string $case): void {
    $fixture = SpeciesSnapshotFixture::create(1);
    $pin = $fixture->sourceSha();
    if ($case === 'file') {
        file_put_contents($fixture->source, 'extra', FILE_APPEND);
    } elseif ($case === 'report') {
        $report = json_decode(file_get_contents($fixture->report), true);
        $report['statistics']['species'] = 2;
        file_put_contents($fixture->report, json_encode($report));
    } else {
        $db = new PDO('sqlite:' . $fixture->source);
        $raw = json_decode($db->query('SELECT payload FROM species')->fetchColumn(), true);
        $raw['common_names'][0]['name'] = 'Changed';
        $db->exec('UPDATE species SET payload=' . $db->quote(json_encode($raw)));
        $pin = $fixture->sourceSha();
    }
    expect(fn() => (new ResearchSnapshot(new TaxonomyProjection()))->prepare($fixture->source, $pin, $fixture->report, $fixture->reportSha()))->toThrow(InvalidArgumentException::class);
})->with(['file','report','content']);

it('exposes unresolved source disagreement without copying habitat values or biological claims', function (): void {
    $raw = SpeciesSnapshotFixture::entry(1);
    $raw['conflicts'] = ['environment.marine'];
    $raw['environment'] = ['marine' => ['value' => null,'evidence' => [['value' => true],['value' => false]]]];
    $projected = (new TaxonomyProjection())->project($raw);
    expect($projected['source_conflicts'])->toBe([['kind' => 'source_metadata_disagreement','status' => 'unresolved','source_ids' => ['col:317005:TEST1','fishbase:1']]]);
    expect(CanonicalJson::encode($projected))->not->toContain('environment.marine', 'biological_traits', 'source_value');
});

it('rejects any published source ID which the report explicitly excluded or left unmatched', function (string $case): void {
    $fixture = SpeciesSnapshotFixture::create(1);
    $report = json_decode(file_get_contents($fixture->report), true);
    if ($case === 'excluded') {
        $report['excluded_extinct_source_ids'] = ['fishbase:1'];
    } else {
        $report['unmatched_fishbase'] = [['taxon_id' => 'fishbase:1','scientific_name' => 'Perca exemplar1','reason' => 'no_exact_accepted_name']];
    }
    $bytes = CanonicalJson::encode($report);
    file_put_contents($fixture->report, $bytes);
    $db = new PDO('sqlite:' . $fixture->source);
    $db->prepare("UPDATE catalog_metadata SET value=? WHERE key='merge_report'")->execute([$bytes]);
    expect(fn() => (new ResearchSnapshot(new TaxonomyProjection()))->prepare($fixture->source, $fixture->sourceSha(), $fixture->report, $fixture->reportSha()))->toThrow(InvalidArgumentException::class);
})->with(['excluded','unmatched']);

it('does not promote an unknown foundation extinction status into reported extant', function (): void {
    $raw = SpeciesSnapshotFixture::entry(1);
    $raw['extinct'] = false;
    $raw['extinction_status'] = 'reported_extant';
    expect(fn() => (new TaxonomyProjection())->project($raw))->toThrow(InvalidArgumentException::class);
});

it('creates an exclusive restrictive taxonomy stage and removes it when its lifetime ends', function (): void {
    $fixture = SpeciesSnapshotFixture::create(1);
    $stage = (new ResearchSnapshot(new TaxonomyProjection()))->prepare($fixture->source, $fixture->sourceSha(), $fixture->report, $fixture->reportSha());
    $path = $stage->path;
    expect(is_file($path))->toBeTrue()->and(fileperms($path) & 0777)->toBe(0600);
    expect(basename($path))->toMatch('/^fishtactix-species-[a-f0-9]{32}\.sqlite$/D');
    unset($stage);
    expect(file_exists($path))->toBeFalse();
});

it('removes an allocated taxonomy stage when later row validation fails', function (): void {
    $before = glob(sys_get_temp_dir() . '/fishtactix-species-*.sqlite') ?: [];
    sort($before);
    $fixture = SpeciesSnapshotFixture::create(1, static function (array $raw): array {
        $raw['common_names'][0]['source_ids'] = ['foreign:1'];
        return $raw;
    });
    expect(fn() => (new ResearchSnapshot(new TaxonomyProjection()))->prepare($fixture->source, $fixture->sourceSha(), $fixture->report, $fixture->reportSha()))->toThrow(InvalidArgumentException::class);
    $after = glob(sys_get_temp_dir() . '/fishtactix-species-*.sqlite') ?: [];
    sort($after);
    expect($after)->toBe($before);
});
