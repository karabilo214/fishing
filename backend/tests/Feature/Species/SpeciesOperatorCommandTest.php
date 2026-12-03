<?php

declare(strict_types=1);

use App\Modules\Species\Application\CatalogueImporter;
use App\Shared\Contracts\Audit\AuditTrail;
use Illuminate\Support\Facades\DB;
use Tests\Support\SpeciesSnapshotFixture;

function operatorSpeciesRelease(SpeciesSnapshotFixture $fixture): array
{
    $importer = app(CatalogueImporter::class);
    return $importer->publish($importer->prepare($fixture->source, $fixture->sourceSha(), $fixture->report, $fixture->reportSha()));
}

it('enables only the exact complete active taxonomy source with console audit and idempotent replay', function (): void {
    $fixture = SpeciesSnapshotFixture::create(2);
    $release = operatorSpeciesRelease($fixture);
    $id = 'species-taxonomy-catalogue-v1';
    $before = DB::table('data_providers')->where('id', $id)->first();
    $others = DB::table('data_providers')->where('id', '<>', $id)->orderBy('id')->get()->toJson();
    expect($before->enabled)->toBeFalse();
    $this->artisan('species:enable', ['version' => $release['version']])->assertSuccessful();
    $enabled = DB::table('data_providers')->where('id', $id)->first();
    expect($enabled->enabled)->toBeTrue();
    foreach (['licence','commercial_use','cost_model','cost_note','daily_quota','capabilities','terms_url'] as $field) {
        expect($enabled->$field)->toBe($before->$field);
    }
    expect(DB::table('data_providers')->where('id', '<>', $id)->orderBy('id')->get()->toJson())->toBe($others);
    $audit = DB::table('audit_logs')->where('action', 'species.catalogue.enabled')->sole();
    expect($audit->subject_type)->toBe('data_provider')->and($audit->subject_id)->toBe($id)->and(json_decode($audit->context, true))->toBe(['count' => 2,'channel' => 'console','version' => $release['version']]);
    $this->travel(1)->minutes();
    $this->artisan('species:enable', ['version' => $release['version']])->assertSuccessful();
    expect(DB::table('data_providers')->where('id', $id)->first()->updated_at)->toBe($enabled->updated_at);
    expect(DB::table('audit_logs')->where('action', 'species.catalogue.enabled')->count())->toBe(1);
});

it('rejects a missing wrong malformed or unsealed expected release without source or audit mutation', function (string $case): void {
    $version = str_repeat('f', 64);
    if ($case === 'wrong') {
        $fixture = SpeciesSnapshotFixture::create(1);
        operatorSpeciesRelease($fixture);
    }
    if ($case === 'unsealed') {
        DB::table('species_catalogue_releases')->insert(['version' => $version,'count' => 1,'canonical_bytes' => 1,'canonical_gzip_bytes' => 1,'sources' => '[]','source_report' => '{}','source_sha256' => str_repeat('a', 64),'report_sha256' => str_repeat('b', 64),'published_at' => now()]);
        DB::table('species_catalogue_control')->where('id', 1)->update(['active_version' => $version]);
    }
    $this->artisan('species:enable', ['version' => $case === 'malformed' ? 'bad' : $version])->assertFailed();
    expect(DB::table('data_providers')->where('id', 'species-taxonomy-catalogue-v1')->value('enabled'))->toBeFalse();
    expect(DB::table('audit_logs')->where('action', 'species.catalogue.enabled')->count())->toBe(0);
})->with(['missing','wrong','malformed','unsealed']);

it('rejects a sealed but incomplete release before changing the registry', function (): void {
    $version = str_repeat('f', 64);
    DB::table('species_catalogue_releases')->insert(['version' => $version,'count' => 1,'canonical_bytes' => 1,'canonical_gzip_bytes' => 1,'sources' => '[]','source_report' => '{}','source_sha256' => str_repeat('a', 64),'report_sha256' => str_repeat('b', 64),'published_at' => now()]);
    DB::table('species_catalogue_releases')->where('version', $version)->update(['sealed' => true]);
    DB::table('species_catalogue_control')->where('id', 1)->update(['active_version' => $version]);
    $this->artisan('species:enable', ['version' => $version])->assertFailed();
    expect(DB::table('data_providers')->where('id', 'species-taxonomy-catalogue-v1')->value('enabled'))->toBeFalse();
    expect(DB::table('audit_logs')->where('action', 'species.catalogue.enabled')->count())->toBe(0);
});

it('rolls back registry enable if recording console approval fails', function (): void {
    $fixture = SpeciesSnapshotFixture::create(1);
    $release = operatorSpeciesRelease($fixture);
    app()->instance(AuditTrail::class, new class implements AuditTrail {
        public function record(string $action, ?string $subjectType = null, ?string $subjectId = null, array $context = []): void
        {
            throw new RuntimeException('Synthetic audit failure.');
        }
    });
    $this->artisan('species:enable', ['version' => $release['version']])->assertFailed();
    expect(DB::table('data_providers')->where('id', 'species-taxonomy-catalogue-v1')->value('enabled'))->toBeFalse();
});

it('does not activate a source when the required version argument is missing', function (): void {
    expect(fn() => Illuminate\Support\Facades\Artisan::call('species:enable'))->toThrow(Symfony\Component\Console\Exception\RuntimeException::class, 'Not enough arguments');
    expect(DB::table('data_providers')->where('id', 'species-taxonomy-catalogue-v1')->value('enabled'))->toBeFalse();
    expect(DB::table('audit_logs')->where('action', 'species.catalogue.enabled')->count())->toBe(0);
});
