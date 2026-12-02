<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Evaluation\EvaluationRunner;
use App\Modules\Ai\Application\Instructions\BundledInstructions;
use App\Modules\Ai\Application\TaskRegistry;
use App\Modules\Ai\Domain\RegistryManifest;
use App\Modules\Ai\Infrastructure\Http\TransportPrompt;
use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;

it('composes all ten pinned candidate instructions from the exact common and task source bytes', function (): void {
    $bundle = app(BundledInstructions::class);
    $directory = base_path('app/Modules/Ai/Resources/instructions/v1');
    $hashes = [];
    foreach (AiTaskType::cases() as $task) {
        $text = $bundle->read($task);
        $expected = file_get_contents($directory . '/common.txt') . "\n" . file_get_contents($directory . '/tasks/' . strtolower($task->value) . '.txt');
        expect($text->body)->toBe($expected)->and($text->task)->toBe($task)->and($text->version)->toBe(BundledInstructions::VERSION)
            ->and($text->sha256)->toBe(hash('sha256', $expected))->and(strlen($text->body))->toBeLessThanOrEqual(100000);
        $hashes[] = $text->sha256;
    }
    expect(array_unique($hashes))->toHaveCount(10);
    $manifest = RegistryManifest::fromJson($bundle->registryJson());
    expect($manifest->instructions)->toHaveCount(10)->and($manifest->models)->toBe([])->and($manifest->tasks)->toBe([]);
    Http::assertNothingSent();
});

it('fails closed on changed missing or mismatched bundle files', function (string $target): void {
    $source = base_path('app/Modules/Ai/Resources/instructions/v1');
    $directory = sys_get_temp_dir() . '/ai-instructions-' . Str::uuid();
    mkdir($directory, 0700);
    mkdir($directory . '/tasks', 0700);
    $files = ['index.json', 'common.txt', 'tasks/daily_recommendation.txt'];
    try {
        foreach ($files as $file) {
            copy($source . '/' . $file, $directory . '/' . $file);
        }
        if ($target === 'missing') {
            unlink($directory . '/tasks/daily_recommendation.txt');
        } else {
            file_put_contents($directory . '/' . $target, 'UNAPPROVED_INSTRUCTION');
        }
        expect(fn() => (new BundledInstructions($directory))->read(AiTaskType::DailyRecommendation))->toThrow(AiConfigurationUnavailable::class);
    } finally {
        foreach ($files as $file) {
            if (is_file($directory . '/' . $file)) {
                unlink($directory . '/' . $file);
            }
        }
        rmdir($directory . '/tasks');
        rmdir($directory);
    }
})->with(['index.json', 'common.txt', 'tasks/daily_recommendation.txt', 'missing']);

it('shows and exports real candidate bodies without selecting models or activating routes', function (): void {
    $bundle = app(BundledInstructions::class);
    expect(Artisan::call('ai:instructions:show', ['task' => 'DAILY_RECOMMENDATION']))->toBe(0);
    expect(rtrim(Artisan::output(), "\n"))->toBe(rtrim($bundle->read(AiTaskType::DailyRecommendation)->body, "\n"));
    expect(Artisan::call('ai:instructions:export'))->toBe(0);
    $manifest = RegistryManifest::fromJson(Artisan::output());
    expect($manifest->instructions)->toHaveCount(10)->and($manifest->models)->toBe([])->and($manifest->tasks)->toBe([])
        ->and(config('ai.routes'))->toBe([])->and(config('ai.budget.enabled'))->toBeFalse();
    expect(Artisan::call('ai:instructions:show', ['task' => '../../common']))->toBe(1);
    Http::assertNothingSent();
});

it('registers candidate bodies idempotently without models task routes or provider calls', function (): void {
    expect(Artisan::call('ai:instructions:import'))->toBe(0);
    expect(Artisan::call('ai:instructions:import'))->toBe(0);
    expect(DB::table('ai_instruction_versions')->count())->toBe(10)->and(DB::table('ai_models')->count())->toBe(0)
        ->and(DB::table('ai_task_versions')->count())->toBe(0)->and(DB::table('ai_provider_calls')->count())->toBe(0)
        ->and(DB::table('ai_budget_reservations')->count())->toBe(0);
    foreach (AiTaskType::cases() as $task) {
        $text = app(BundledInstructions::class)->read($task);
        $row = DB::table('ai_instruction_versions')->where('task_type', $task->value)->where('version', $text->version)->first();
        expect($row->body)->toBe($text->body)->and($row->sha256)->toBe($text->sha256);
    }
    Http::assertNothingSent();
});

it('rolls back the entire instruction import on an immutable version conflict', function (): void {
    app(TaskRegistry::class)->import(RegistryManifest::fromJson(json_encode(['schema_version' => 'ai-registry/v1', 'models' => [], 'tasks' => [],
        'instructions' => [['task_type' => 'SESSION_SUMMARY', 'version' => BundledInstructions::VERSION, 'body' => 'PRIVATE_EXISTING_INSTRUCTION']]], JSON_THROW_ON_ERROR)));
    expect(Artisan::call('ai:instructions:import'))->toBe(1);
    expect(Artisan::output())->not->toContain('PRIVATE_EXISTING_INSTRUCTION');
    expect(DB::table('ai_instruction_versions')->count())->toBe(1)
        ->and(DB::table('ai_instruction_versions')->value('body'))->toBe('PRIVATE_EXISTING_INSTRUCTION');
});

it('links each real candidate to exact task evaluation exports and the actual transport wrapper', function (): void {
    expect(Artisan::call('ai:instructions:import'))->toBe(0);
    $tasks = [];
    foreach (AiTaskType::cases() as $task) {
        $tasks[] = ['task_type' => $task->value, 'version' => 'prompt-test/v1', 'model_key' => 'prompt-test-model',
            'instruction_version' => BundledInstructions::VERSION, 'input_contract_version' => 'ai-input/v1', 'output_contract_version' => 'ai-output/v2', 'max_output_tokens' => 1024];
    }
    app(TaskRegistry::class)->import(RegistryManifest::fromJson(json_encode(['schema_version' => 'ai-registry/v1', 'instructions' => [], 'tasks' => $tasks,
        'models' => [['key' => 'prompt-test-model', 'provider' => 'fixture', 'remote_model' => 'fixture-snapshot', 'accepts_images' => true, 'max_output_tokens' => 4096]]], JSON_THROW_ON_ERROR)));
    foreach (AiTaskType::cases() as $task) {
        $configuration = app(AiTaskRegistry::class)->resolve($task, 'prompt-test/v1');
        $text = app(BundledInstructions::class)->read($task);
        $requests = app(EvaluationRunner::class)->requests($task, 'prompt-test/v1', 1);
        expect($requests['requests'])->not->toBe([])->and($configuration->instructionSha256)->toBe($text->sha256);
        foreach ($requests['requests'] as $request) {
            expect($request['instruction'])->toBe($text->body);
            $call = new AiModelCall($configuration, $request['input_json'], $request['output_schema'], 1.0, hash('sha256', $request['case_id']));
            expect(TransportPrompt::instruction($call, 'fixture'))->toBe($text->body . "\n\nReturn exactly one JSON object conforming to the following JSON Schema. Do not use Markdown fences.\n" . $request['output_schema']);
        }
    }
    Http::assertNothingSent();
});
