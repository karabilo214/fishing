<?php

declare(strict_types=1);

use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\File;
use Tests\Support\ResearchPackageFixture;

beforeEach(function (): void {
    $this->researchDirectory = storage_path('framework/testing/research-' . bin2hex(random_bytes(8)));
    File::makeDirectory($this->researchDirectory, 0755, true);
    $this->documents = ResearchPackageFixture::encode(ResearchPackageFixture::data());
    foreach (['pack', 'registry'] as $name) {
        File::put($this->researchDirectory . '/' . $name . '.json', $this->documents[$name]);
    }
    File::put($this->researchDirectory . '/facts.json', json_encode([...ResearchPackageFixture::scope(), 'density_per_m2' => 2, 'private_note' => 'private-test-marker'], JSON_THROW_ON_ERROR));
    $this->arguments = ['pack' => $this->researchDirectory . '/pack.json', 'registry' => $this->researchDirectory . '/registry.json', 'candidate' => 'synthetic-density', 'facts' => $this->researchDirectory . '/facts.json', '--sha256' => $this->documents['pin'], '--gain' => '5'];
});

afterEach(function (): void {
    File::deleteDirectory($this->researchDirectory);
});

it('runs the verified pipeline without inventing a baseline or echoing private facts', function (): void {
    expect(Artisan::call('bite:research-preview', $this->arguments))->toBe(0);
    $output = Artisan::output();
    $result = json_decode($output, true, 512, JSON_THROW_ON_ERROR);
    expect($result['status'])->toBe('applicable_in_sandbox')
        ->and($result['index'])->toBeNull()
        ->and($result['preview_interval'])->toBeNull()
        ->and($output)->not->toContain('private-test-marker');
});

it('keeps a supplied baseline explicitly experimental', function (): void {
    expect(Artisan::call('bite:research-preview', [...$this->arguments, '--baseline' => '50']))->toBe(0);
    $result = json_decode(Artisan::output(), true, 512, JSON_THROW_ON_ERROR);
    expect($result['assumed_baseline'])->toEqual(50)
        ->and($result['eligible_for_index'])->toBeFalse()
        ->and($result['index'])->toBeNull();
});

it('fails closed without a valid independent checksum', function (): void {
    $this->artisan('bite:research-preview', [...$this->arguments, '--sha256' => str_repeat('0', 64)])
        ->expectsOutputToContain('Research package or input validation failed.')
        ->assertFailed();
});

it('rejects nonlocal inputs and missing explicit gain', function (string $mutation): void {
    $arguments = $this->arguments;
    if ($mutation === 'nonlocal') {
        $arguments['pack'] = 'https://example.org/source.json';
    } else {
        unset($arguments['--gain']);
    }
    $this->artisan('bite:research-preview', $arguments)->assertFailed();
})->with(['nonlocal', 'missing gain']);
