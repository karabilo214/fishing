<?php

declare(strict_types=1);

use App\Modules\Recommendation\Application\BiteIndexService;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\File;

beforeEach(function (): void {
    $this->indexDirectory = storage_path('framework/testing/bite-index-' . bin2hex(random_bytes(8)));
    File::makeDirectory($this->indexDirectory, 0755, true);
    /** @var array{functions: list<array<string, mixed>>} $fixture */
    $fixture = json_decode((string) file_get_contents(base_path('tests/Fixtures/bite-index-assessments.json')), true, 64, JSON_THROW_ON_ERROR);
    $this->packageJson = json_encode([
        'format' => 'fishtactix.discovery-package/v1',
        'package_version' => '9.9.9',
        'source_run' => ['run_id' => 'synthetic', 'result_sha256' => str_repeat('c', 64), 'policy_version' => '1.1.0'],
        'index_mapping' => null,
        'functions' => $fixture['functions'],
        'experimental' => [],
    ], JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION);
    File::put($this->indexDirectory . '/package.json', $this->packageJson);
    File::put($this->indexDirectory . '/facts.json', json_encode(['country' => 'FI', 'method' => 'rod_and_line', 'month' => 6, 'water_temperature' => 290.0, 'private_note' => 'private-test-marker'], JSON_THROW_ON_ERROR));
    $this->app->forgetInstance(BiteIndexService::class);
});

afterEach(function (): void {
    File::deleteDirectory($this->indexDirectory);
});

function configureBiteIndexPackage(string $path, string $pin): void
{
    config(['recommendation.discovery_package.path' => $path, 'recommendation.discovery_package.sha256' => $pin]);
}

it('computes the activity index with the pinned package without echoing private facts', function (): void {
    configureBiteIndexPackage($this->indexDirectory . '/package.json', hash('sha256', $this->packageJson));

    expect(Artisan::call('bite:index', ['species' => 'Esox lucius', 'facts' => $this->indexDirectory . '/facts.json']))->toBe(0);
    $output = Artisan::output();
    $result = json_decode($output, true, 512, JSON_THROW_ON_ERROR);
    expect($result['status'])->toBe('computed')
        ->and($result['index'])->toBeGreaterThan(50.0)->toBeLessThanOrEqual(85.0)
        ->and($result['completeness'])->toEqualWithDelta(1 / 3, 1e-12)
        ->and($result['package']['version'])->toBe('9.9.9')
        ->and($output)->not->toContain('private-test-marker');
});

it('reports no package when none is configured', function (): void {
    configureBiteIndexPackage('', '');

    expect(Artisan::call('bite:index', ['species' => 'Esox lucius', 'facts' => $this->indexDirectory . '/facts.json']))->toBe(0);
    $result = json_decode(Artisan::output(), true, 512, JSON_THROW_ON_ERROR);
    expect($result['status'])->toBe('no_package')->and($result['index'])->toBeNull();
});

it('refuses a package that does not match its pin', function (): void {
    configureBiteIndexPackage($this->indexDirectory . '/package.json', str_repeat('0', 64));

    expect(Artisan::call('bite:index', ['species' => 'Esox lucius', 'facts' => $this->indexDirectory . '/facts.json']))->toBe(1);
});

it('refuses a half-configured package', function (): void {
    configureBiteIndexPackage($this->indexDirectory . '/package.json', '');

    expect(fn() => app(BiteIndexService::class)->package())->toThrow(RuntimeException::class);
});
