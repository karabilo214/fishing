<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Evaluation\EvaluationCorpus;
use App\Modules\Ai\Application\Evaluation\EvaluationMetrics;
use App\Modules\Ai\Application\Evaluation\EvaluationRunner;
use App\Modules\Ai\Application\Evaluation\RecordedSamples;
use App\Shared\Contracts\Ai\AiObjectVerifier;
use App\Shared\Contracts\Ai\AiTaskType;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\Support\AiGatewayFixture;

/** @return array<string, mixed> */
function evaluationRecords(): array
{
    $runner = app(EvaluationRunner::class);
    $requests = $runner->requests(AiTaskType::SessionSummary, 'primary/v1', 1);
    $cases = app(EvaluationCorpus::class)->cases();
    $samples = [];
    foreach ($requests['requests'] as $request) {
        $samples[] = array_intersect_key($request, array_flip(['case_id', 'sample', 'task_version', 'configuration_sha256', 'input_sha256', 'disclosure_sha256']))
            + ['status' => 'complete', 'output_json' => $cases[$request['case_id']]->outputJson, 'latency_ms' => null, 'usage' => null, 'review' => null];
    }
    return ['schema_version' => 'ai-evaluation-records/v1', 'suite_sha256' => EvaluationCorpus::SHA256, 'label' => 'test-candidate',
        'tasks' => ['SESSION_SUMMARY'], 'repetitions' => 1, 'samples' => $samples];
}

beforeEach(function (): void {
    AiGatewayFixture::register(AiGatewayFixture::manifest());
    $this->runner = app(EvaluationRunner::class);
});

afterEach(function (): void {
    CarbonImmutable::setTestNow();
});

it('runs the pinned corpus through real checks without transport accounting or claimed model quality', function (): void {
    CarbonImmutable::setTestNow('2040-01-01T00:00:00Z');
    $report = $this->runner->fixtures();
    expect($report['case_count'])->toBe(68)->and($report['mismatches'])->toBe(0)
        ->and($report['known_prose_issues_accepted_by_structural_checks'])->toBe(3)
        ->and($report['source'])->toBe('synthetic_regression')->and($report['quality_status'])->toBe('not_evaluated')
        ->and($report['release_approved'])->toBeFalse()->and($report['provider_calls'])->toBe(0)
        ->and($report['latency_ms'])->toBeNull()->and($report['reported_cost'])->toBeNull()
        ->and(CarbonImmutable::now('UTC')->year)->toBe(2040)
        ->and(DB::table('ai_requests')->count())->toBe(0)->and(DB::table('ai_provider_calls')->count())->toBe(0)
        ->and(DB::table('ai_budget_reservations')->count())->toBe(0);
    $tasks = array_unique(array_column($report['rows'], 'task'));
    expect($tasks)->toHaveCount(10);
    foreach (app()->tagged(AiObjectVerifier::TAG) as $verifier) {
        expect($verifier)->not->toBeInstanceOf(App\Modules\Ai\Application\Evaluation\FixtureAccess::class);
    }
    Http::assertNothingSent();
});

it('exports only synthetic minimized generation probes with exact versions and repeat counts', function (): void {
    $requests = $this->runner->requests(AiTaskType::SessionSummary, 'primary/v1', 2);
    expect($requests['schema_version'])->toBe('ai-evaluation-requests/v1')->and($requests['requests'])->toHaveCount(16);
    $encoded = json_encode($requests, JSON_THROW_ON_ERROR);
    expect($encoded)->not->toContain('CANARY', 'response_regression', 'prose-false');
    $records = evaluationRecords();
    $report = $this->runner->recorded(RecordedSamples::fromJson(json_encode($records, JSON_THROW_ON_ERROR)));
    expect($report['complete_capture'])->toBeTrue()->and($report['recorded_samples'])->toBe(8)
        ->and($report['outcomes'])->toBe(['accepted' => 8])->and($report['release_approved'])->toBeFalse()
        ->and($report['source'])->toBe('recorded_unverified')->and($report['metrics']['unknown_cost_samples'])->toBe(8)
        ->and($report['metrics']['latency_p95_ms'])->toBeNull();
    expect(json_encode($report, JSON_THROW_ON_ERROR))->not->toContain('CANARY', 'Check local rules', 'Synthetic contract regression');
});

it('does not hide missing recordings or compare different scopes', function (): void {
    $records = evaluationRecords();
    array_pop($records['samples']);
    $report = $this->runner->recorded(RecordedSamples::fromJson(json_encode($records, JSON_THROW_ON_ERROR)));
    expect($report['missing_samples'])->toBe(1)->and($report['complete_capture'])->toBeFalse()->and($report['expected_samples'])->toBe(8)
        ->and($report['outcomes']['missing_capture'])->toBe(1);
    $other = $records;
    $other['tasks'] = ['DAILY_RECOMMENDATION'];
    $other['samples'] = [];
    expect(fn() => $this->runner->compare(RecordedSamples::fromJson(json_encode($records, JSON_THROW_ON_ERROR)), RecordedSamples::fromJson(json_encode($other, JSON_THROW_ON_ERROR))))->toThrow(InvalidArgumentException::class);
});

it('rejects unbound duplicate or regression-only recorded samples', function (string $change): void {
    $records = evaluationRecords();
    if ($change === 'duplicate') {
        $records['samples'][] = $records['samples'][0];
    } elseif ($change === 'case_id') {
        $records['samples'][0]['case_id'] = 'malformed-json';
    } else {
        $records['samples'][0][$change] = str_repeat('a', 64);
    }
    expect(fn() => $this->runner->recorded(RecordedSamples::fromJson(json_encode($records, JSON_THROW_ON_ERROR))))->toThrow(InvalidArgumentException::class);
})->with(['duplicate', 'case_id', 'configuration_sha256', 'input_sha256', 'disclosure_sha256']);

it('pairs exact cases and preserves qualitative reviews without turning them into approval', function (): void {
    $before = evaluationRecords();
    $after = $before;
    $after['label'] = 'after';
    $after['samples'][0]['output_json'] = '{';
    $after['samples'][1]['review'] = array_fill_keys(EvaluationMetrics::REVIEW, 'acceptable');
    $after['samples'][1]['review']['usefulness'] = 'issue';
    array_pop($after['samples']);
    $report = $this->runner->compare(RecordedSamples::fromJson(json_encode($before, JSON_THROW_ON_ERROR)), RecordedSamples::fromJson(json_encode($after, JSON_THROW_ON_ERROR)));
    expect($report['changes'])->toHaveCount(3)->and($report['changes'][0]['before'])->toBe('accepted')->and($report['changes'][0]['after'])->toBe('structure')
        ->and($report['candidate']['manual_review']['usefulness']['issue'])->toBe(1)
        ->and($report['candidate']['release_approved'])->toBeFalse();
});

it('keeps exact reported costs currencies meters and nearest rank latency separate from unknown', function (): void {
    $records = evaluationRecords();
    $records['samples'][0]['usage'] = ['units' => [['meter' => 'input_tokens', 'quantity' => PHP_INT_MAX, 'unit' => 'token'], ['meter' => 'cached_input_tokens', 'quantity' => 10, 'unit' => 'token']], 'cost' => ['amount' => '0.000000000000000000000001', 'currency' => 'USD']];
    $records['samples'][1]['usage'] = ['units' => [['meter' => 'input_tokens', 'quantity' => PHP_INT_MAX, 'unit' => 'token']], 'cost' => ['amount' => '0.000000000000000000000002', 'currency' => 'USD']];
    $records['samples'][2]['usage'] = ['units' => [], 'cost' => ['amount' => '0', 'currency' => 'EUR']];
    $records['samples'][0]['latency_ms'] = 0;
    $records['samples'][1]['latency_ms'] = 20;
    $records['samples'][2]['latency_ms'] = 10;
    $report = $this->runner->recorded(RecordedSamples::fromJson(json_encode($records, JSON_THROW_ON_ERROR)));
    $metrics = $report['metrics'];
    expect($metrics['reported_costs'])->toBe(['fixture-primary:EUR' => '0.000000000000000000000000', 'fixture-primary:USD' => '0.000000000000000000000003'])
        ->and($metrics['reported_meters']['fixture-primary:input_tokens:token'])->toBe('18446744073709551614')
        ->and($metrics['reported_meters']['fixture-primary:cached_input_tokens:token'])->toBe('10')
        ->and($metrics['unknown_cost_samples'])->toBe(5)->and($metrics['latency_p50_ms'])->toBe(10)->and($metrics['latency_p95_ms'])->toBe(20)
        ->and($metrics['unknown_latency_samples'])->toBe(5);
});

it('rejects malformed reviews usage and submission formats rather than inventing defaults', function (string $mode): void {
    $records = evaluationRecords();
    if ($mode === 'review') {
        $records['samples'][0]['review'] = ['usefulness' => 'excellent'];
    } elseif ($mode === 'usage') {
        $records['samples'][0]['usage'] = ['units' => [], 'cost' => ['amount' => 0.1, 'currency' => 'USD']];
    } elseif ($mode === 'extra') {
        $records['api_key'] = 'DO_NOT_PRINT';
    } else {
        $records['suite_sha256'] = str_repeat('0', 64);
    }
    expect(fn() => $this->runner->recorded(RecordedSamples::fromJson(json_encode($records, JSON_THROW_ON_ERROR))))->toThrow(InvalidArgumentException::class);
})->with(['review', 'usage', 'extra', 'suite']);

it('detects corpus tampering and provides safe offline CLI commands', function (): void {
    $path = tempnam(sys_get_temp_dir(), 'ai-eval-test-');
    try {
        file_put_contents($path, 'PRIVATE_CANARY');
        expect(fn() => (new EvaluationCorpus($path))->cases())->toThrow(InvalidArgumentException::class);
        expect(Artisan::call('ai:evaluate'))->toBe(0);
        $report = json_decode(Artisan::output(), true, flags: JSON_THROW_ON_ERROR);
        expect($report['mismatches'])->toBe(0);
        expect(Artisan::call('ai:evaluate', ['records' => $path]))->toBe(1);
        expect(Artisan::output())->not->toContain('PRIVATE_CANARY');
        expect(Artisan::call('ai:evaluate:export', ['task' => 'SESSION_SUMMARY', 'version' => 'primary/v1']))->toBe(0);
        expect(Artisan::call('ai:evaluate:export', ['task' => 'SESSION_SUMMARY', 'version' => 'absent']))->toBe(1);
        expect(Artisan::call('ai:evaluate:export', ['task' => 'BAD', 'version' => 'primary/v1']))->toBe(1);
        expect(Artisan::call('ai:evaluate', ['--baseline' => $path]))->toBe(1);
        file_put_contents($path, json_encode(evaluationRecords(), JSON_THROW_ON_ERROR));
        expect(Artisan::call('ai:evaluate', ['records' => $path, '--baseline' => $path]))->toBe(0);
    } finally {
        unlink($path);
    }
});

it('rejects cherry picking different model configurations within one task run', function (): void {
    $records = evaluationRecords();
    $configuration = app(App\Shared\Contracts\Ai\AiTaskRegistry::class)->resolve(AiTaskType::SessionSummary, 'fallback/v1');
    $records['samples'][0]['task_version'] = 'fallback/v1';
    $records['samples'][0]['configuration_sha256'] = app(App\Modules\Ai\Application\Evaluation\EvaluationKernel::class)->fingerprint($configuration);
    expect(fn() => $this->runner->recorded(RecordedSamples::fromJson(json_encode($records, JSON_THROW_ON_ERROR))))->toThrow(InvalidArgumentException::class);
});

final class EvaluationRemoteProbe
{
    public mixed $context;
    public static bool $touched = false;
    /**  */
    public function url_stat(string $path, int $flags): false
    {
        self::$touched = true;
        return false;
    }
}

it('rejects stream wrapper paths before touching any remote transport', function (): void {
    stream_wrapper_register('evaluationremote', EvaluationRemoteProbe::class);
    EvaluationRemoteProbe::$touched = false;
    try {
        expect(fn() => RecordedSamples::read('evaluationremote://private-records'))->toThrow(InvalidArgumentException::class);
        expect(EvaluationRemoteProbe::$touched)->toBeFalse();
    } finally {
        stream_wrapper_unregister('evaluationremote');
    }
});
