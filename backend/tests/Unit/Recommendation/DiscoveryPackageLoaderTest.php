<?php

declare(strict_types=1);

use App\Modules\Recommendation\Infrastructure\BiteIndex\DiscoveryPackageLoader;

/** @return list<array{name: string, function: array<string, mixed>, facts: array<string, mixed>, expected: array<string, mixed>}> */
function discoveryCases(): array
{
    /** @var list<array{name: string, function: array<string, mixed>, facts: array<string, mixed>, expected: array<string, mixed>}> */
    return json_decode((string) file_get_contents(__DIR__ . '/../../Fixtures/discovery-functions.json'), true, 64, JSON_THROW_ON_ERROR);
}

/** @return array<string, mixed> */
function discoveryPackage(): array
{
    $functions = [];
    foreach (discoveryCases() as $case) {
        $functions[$case['function']['id']] = $case['function'];
    }

    return [
        'format' => 'fishtactix.discovery-package/v1',
        'package_version' => '0.1.0',
        'source_run' => ['run_id' => 'synthetic', 'experiment_id' => 'synthetic', 'result_sha256' => str_repeat('b', 64), 'policy_version' => '1.0.0'],
        'index_mapping' => null,
        'note' => 'Synthetic shared example.',
        'functions' => array_values($functions),
        'experimental' => [['id' => 'esox-lucius:boat:glm_poisson', 'dataset' => 'synthetic', 'status' => 'experimental', 'export_blocker' => null, 'failed_checks' => ['bootstrap_lower_bound']]],
    ];
}

/** @param array<string, mixed> $data @return array{string, string} */
function discoveryEncode(array $data): array
{
    $json = json_encode($data, JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION);

    return [$json, hash('sha256', $json)];
}

it('loads confirmed functions and matches the Python reference evaluation', function (): void {
    [$json, $pin] = discoveryEncode(discoveryPackage());
    $package = (new DiscoveryPackageLoader())->load($json, $pin);

    expect($package->packageSha256)->toBe($pin)
        ->and($package->functions)->toHaveCount(3)
        ->and($package->experimentalEntries)->toBe(1);

    foreach (discoveryCases() as $case) {
        $actual = $package->function($case['function']['id'])->evaluate($case['facts'])->toArray();
        $expected = $case['expected'];
        expect($actual['status'])->toBe($expected['status'], $case['name'])
            ->and($actual['index'])->toBeNull()
            ->and($actual['missing_fields'])->toBe($expected['missing_fields'])
            ->and($actual['out_of_domain_fields'])->toBe($expected['out_of_domain_fields']);
        if ($expected['rate_multiplier'] === null) {
            expect($actual['rate_multiplier'])->toBeNull()->and($actual['rate_multiplier_interval'])->toBeNull();

            continue;
        }
        /** @var array{float, float} $interval */
        $interval = $expected['rate_multiplier_interval'];
        expect($actual['rate_multiplier'])->toEqualWithDelta($expected['rate_multiplier'], 1e-10)
            ->and($actual['rate_multiplier_interval'][0] ?? null)->toEqualWithDelta($interval[0], 1e-10)
            ->and($actual['rate_multiplier_interval'][1] ?? null)->toEqualWithDelta($interval[1], 1e-10);
    }
});

it('accepts a package without confirmed functions', function (): void {
    $data = discoveryPackage();
    $data['functions'] = [];
    [$json, $pin] = discoveryEncode($data);

    expect((new DiscoveryPackageLoader())->load($json, $pin)->functions)->toBe([]);
});

it('rejects changed bytes using the independent pin', function (): void {
    [$json, $pin] = discoveryEncode(discoveryPackage());
    (new DiscoveryPackageLoader())->load($json . ' ', $pin);
})->throws(InvalidArgumentException::class, 'checksum mismatch');

it('rejects functions without sufficient evidence or outside engine support', function (string $mutation): void {
    $data = discoveryPackage();
    /** @var list<array<string, mixed>> $functions */
    $functions = $data['functions'];
    /** @var array<string, mixed> $applicability */
    $applicability = $functions[0]['applicability'];
    /** @var array<string, mixed> $evidence */
    $evidence = $functions[0]['evidence'];
    match ($mutation) {
        'experimental function' => $functions[0]['status'] = 'experimental',
        'single source' => $functions[0]['status'] = 'supported_single_source',
        'unsupported shape' => $functions[0]['shape'] = 'quadratic',
        'formula mismatch' => $functions[0]['formula'] = 'coefficient * x',
        'interval spans zero' => $functions[0]['confidence_interval'] = [-0.01, 0.15],
        'coefficient outside interval' => $functions[0]['coefficient'] = 0.2,
        'numeric string' => $functions[0]['coefficient'] = '0.1',
        'identity link' => $functions[0]['link'] = 'identity',
        'index mapping' => $data['index_mapping'] = ['baseline' => 50],
        'missing licence' => $evidence['licence'] = null,
        'lowercase country' => $applicability['countries'] = ['fi'],
        'invalid month' => $applicability['months'] = [13],
        'reversed range' => $applicability['factor_range'] = [295.0, 275.0],
        'log non-positive domain' => $functions[1]['applicability'] = [...$functions[1]['applicability'], 'factor_range' => [0.0, 0.002]],
        'duplicate function' => $functions[] = $functions[0],
        'hidden confirmed entry' => $data['experimental'] = [['id' => 'x', 'status' => 'confirmed']],
        'wrong format' => $data['format'] = 'fishtactix.candidate-sandbox/v1',
        'gaussian positive curvature' => $functions[2] = [...$functions[2], 'coefficient' => 0.09, 'confidence_interval' => [0.05, 0.12]],
        'gaussian optimum outside range' => $functions[2] = [...$functions[2], 'reference' => 300.0],
        'gaussian inconsistent sigma' => $functions[2]['parameters'] = [...(array) $functions[2]['parameters'], 'sigma' => 5.0],
        'parameters on linear' => $functions[0]['parameters'] = ['sigma' => 1.0],
        'typical outside range' => $functions[0]['typical'] = ['value' => 400.0, 'by_month' => [], 'basis' => 'median'],
        'typical bad month' => $functions[0]['typical'] = ['value' => 285.0, 'by_month' => ['13' => 285.0], 'basis' => 'median'],
        'missing typical' => $functions[0]['typical'] = null,
    };
    $functions[0]['evidence'] = $evidence;
    $functions[0]['applicability'] = $applicability;
    $data['functions'] = $functions;
    [$json, $pin] = discoveryEncode($data);
    (new DiscoveryPackageLoader())->load($json, $pin);
})->with([
    'experimental function', 'single source', 'unsupported shape', 'formula mismatch', 'interval spans zero',
    'coefficient outside interval', 'numeric string', 'identity link', 'index mapping', 'missing licence',
    'lowercase country', 'invalid month', 'reversed range', 'log non-positive domain', 'duplicate function',
    'hidden confirmed entry', 'wrong format', 'gaussian positive curvature',
    'gaussian optimum outside range', 'gaussian inconsistent sigma', 'parameters on linear',
    'typical outside range', 'typical bad month', 'missing typical',
])->throws(InvalidArgumentException::class);

it('rejects a non-numeric factor value at evaluation time', function (): void {
    [$json, $pin] = discoveryEncode(discoveryPackage());
    $function = (new DiscoveryPackageLoader())->load($json, $pin)->functions[0];
    $function->evaluate(['country' => 'FI', 'method' => 'rod_and_line', 'month' => 6, $function->factor => '290']);
})->throws(InvalidArgumentException::class, 'Finite numeric factor');
