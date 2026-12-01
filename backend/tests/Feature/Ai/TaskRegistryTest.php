<?php

declare(strict_types=1);

use App\Modules\Ai\Application\TaskRegistry;
use App\Modules\Ai\Domain\RegistryManifest;
use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Database\QueryException;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;

/** @return array<string, mixed> */
function aiRegistryFixture(): array
{
    return [
        'schema_version' => 'ai-registry/v1',
        'models' => [[
            'key' => 'test-model-v1', 'provider' => 'test-provider', 'remote_model' => 'test-model-2026-12-01',
            'accepts_images' => true, 'max_output_tokens' => 4096,
        ]],
        'instructions' => [[
            'task_type' => 'DAILY_RECOMMENDATION', 'version' => 'instructions/v1',
            'body' => "Test fixture only. Interpret supplied facts; do not invent sources.\nНет данных — укажи пропуск.",
        ]],
        'tasks' => [[
            'task_type' => 'DAILY_RECOMMENDATION', 'version' => 'daily/v1', 'model_key' => 'test-model-v1',
            'instruction_version' => 'instructions/v1', 'input_contract_version' => 'input/v1',
            'output_contract_version' => 'output/v1', 'max_output_tokens' => 1024,
        ]],
    ];
}

/** @param array<string, mixed> $data */
function aiRegistryImport(array $data): void
{
    app(TaskRegistry::class)->import(RegistryManifest::fromJson(json_encode($data, JSON_THROW_ON_ERROR)));
}

beforeEach(function (): void {
    Http::preventStrayRequests();
});

it('has exactly the ten specification task types and no default model or instructions', function (): void {
    expect(array_column(AiTaskType::cases(), 'value'))->toBe([
        'DAILY_RECOMMENDATION', 'TRIP_RECOMMENDATION', 'WATERBODY_ANALYSIS', 'PHOTO_ANALYSIS',
        'FISH_RECOGNITION', 'TACKLE_RECOGNITION', 'ZONE_EVALUATION', 'SESSION_RECOMMENDATION',
        'NO_BITE_ANALYSIS', 'SESSION_SUMMARY',
    ]);
    foreach (AiTaskType::cases() as $task) {
        expect(fn() => app(AiTaskRegistry::class)->resolve($task, 'v1'))->toThrow(AiConfigurationUnavailable::class);
    }
    $this->assertDatabaseCount('ai_models', 0);
    $this->assertDatabaseCount('ai_instruction_versions', 0);
    $this->assertDatabaseCount('ai_task_versions', 0);
    $this->artisan('ai:registry:list')->expectsOutputToContain('SESSION_SUMMARY')->assertSuccessful();
    Http::assertNothingSent();
});

it('resolves an exact immutable snapshot and permits identical repeated imports', function (): void {
    $manifest = aiRegistryFixture();
    aiRegistryImport($manifest);
    aiRegistryImport($manifest);
    $configuration = app(AiTaskRegistry::class)->resolve(AiTaskType::DailyRecommendation, 'daily/v1');
    expect($configuration->task)->toBe(AiTaskType::DailyRecommendation)
        ->and($configuration->version)->toBe('daily/v1')
        ->and($configuration->modelKey)->toBe('test-model-v1')
        ->and($configuration->provider)->toBe('test-provider')
        ->and($configuration->remoteModel)->toBe('test-model-2026-12-01')
        ->and($configuration->acceptsImages)->toBeTrue()
        ->and($configuration->modelMaxOutputTokens)->toBe(4096)
        ->and($configuration->instructionVersion)->toBe('instructions/v1')
        ->and($configuration->instruction)->toBe($manifest['instructions'][0]['body'])
        ->and($configuration->instructionSha256)->toBe(hash('sha256', $configuration->instruction))
        ->and($configuration->inputContractVersion)->toBe('input/v1')
        ->and($configuration->outputContractVersion)->toBe('output/v1')
        ->and($configuration->maxOutputTokens)->toBe(1024);
    $this->assertDatabaseCount('ai_models', 1);
    $this->assertDatabaseCount('ai_instruction_versions', 1);
    $this->assertDatabaseCount('ai_task_versions', 1);
    Http::assertNothingSent();
});

it('supports every task independently and never uses instructions from another task', function (): void {
    $manifest = aiRegistryFixture();
    $instruction = $manifest['instructions'][0];
    $definition = $manifest['tasks'][0];
    $manifest['instructions'] = [];
    $manifest['tasks'] = [];
    foreach (AiTaskType::cases() as $task) {
        $manifest['instructions'][] = [...$instruction, 'task_type' => $task->value, 'body' => 'Fixture for ' . $task->value];
        $manifest['tasks'][] = [...$definition, 'task_type' => $task->value];
    }
    aiRegistryImport($manifest);
    foreach (AiTaskType::cases() as $task) {
        expect(app(AiTaskRegistry::class)->resolve($task, 'daily/v1')->instruction)->toBe('Fixture for ' . $task->value);
    }
    $this->assertDatabaseCount('ai_task_versions', 10);
});

it('keeps historical configurations stable when new revisions are appended', function (): void {
    aiRegistryImport(aiRegistryFixture());
    $manifest = aiRegistryFixture();
    $manifest['models'][0]['key'] = 'test-model-v2';
    $manifest['models'][0]['remote_model'] = 'another-model';
    $manifest['instructions'][0]['version'] = 'instructions/v2';
    $manifest['instructions'][0]['body'] = 'New test instruction.';
    $manifest['tasks'][0]['version'] = 'daily/v2';
    $manifest['tasks'][0]['model_key'] = 'test-model-v2';
    $manifest['tasks'][0]['instruction_version'] = 'instructions/v2';
    aiRegistryImport($manifest);
    expect(app(AiTaskRegistry::class)->resolve(AiTaskType::DailyRecommendation, 'daily/v1')->remoteModel)->toBe('test-model-2026-12-01')
        ->and(app(AiTaskRegistry::class)->resolve(AiTaskType::DailyRecommendation, 'daily/v2')->remoteModel)->toBe('another-model');
    expect(fn() => app(AiTaskRegistry::class)->resolve(AiTaskType::DailyRecommendation, 'latest'))->toThrow(AiConfigurationUnavailable::class);
    expect(fn() => app(AiTaskRegistry::class)->resolve(AiTaskType::TripRecommendation, 'daily/v1'))->toThrow(AiConfigurationUnavailable::class);
});

it('rejects attempts to redefine an existing identity and rolls back the entire import', function (string $collection, string $field, mixed $value): void {
    aiRegistryImport(aiRegistryFixture());
    $manifest = aiRegistryFixture();
    $manifest[$collection][0][$field] = $value;
    array_unshift($manifest['models'], [...aiRegistryFixture()['models'][0], 'key' => 'must-roll-back']);
    expect(fn() => aiRegistryImport($manifest))->toThrow(InvalidArgumentException::class);
    $this->assertDatabaseCount('ai_models', 1);
    expect(app(AiTaskRegistry::class)->resolve(AiTaskType::DailyRecommendation, 'daily/v1')->maxOutputTokens)->toBe(1024);
})->with([
    ['models', 'remote_model', 'changed'], ['models', 'accepts_images', false],
    ['models', 'max_output_tokens', 2048], ['instructions', 'body', 'Changed instructions.'],
    ['tasks', 'max_output_tokens', 512], ['tasks', 'input_contract_version', 'input/v2'],
    ['tasks', 'output_contract_version', 'output/v2'],
]);

it('rejects invalid references and excess output limits atomically', function (string $field, mixed $value): void {
    $manifest = aiRegistryFixture();
    $manifest['tasks'][0][$field] = $value;
    expect(fn() => aiRegistryImport($manifest))->toThrow(Exception::class);
    $this->assertDatabaseCount('ai_models', 0);
    $this->assertDatabaseCount('ai_instruction_versions', 0);
    $this->assertDatabaseCount('ai_task_versions', 0);
})->with([
    ['model_key', 'missing'], ['instruction_version', 'missing'],
    ['task_type', 'PHOTO_ANALYSIS'], ['max_output_tokens', 4097],
]);

it('accepts a limit equal to the model limit and staged imports with existing references', function (): void {
    $manifest = aiRegistryFixture();
    aiRegistryImport([...$manifest, 'tasks' => []]);
    $manifest['models'] = [];
    $manifest['instructions'] = [];
    $manifest['tasks'][0]['max_output_tokens'] = 4096;
    aiRegistryImport($manifest);
    expect(app(AiTaskRegistry::class)->resolve(AiTaskType::DailyRecommendation, 'daily/v1')->maxOutputTokens)->toBe(4096);
});

it('rejects malformed manifests before changing registry state', function (Closure $change): void {
    $manifest = aiRegistryFixture();
    $change($manifest);
    expect(fn() => aiRegistryImport($manifest))->toThrow(InvalidArgumentException::class);
    $this->assertDatabaseCount('ai_models', 0);
})->with([
    'unknown manifest version' => [function (array &$m): void {
        $m['schema_version'] = 'ai-registry/v2';
    }],
    'missing field' => [function (array &$m): void {
        unset($m['models']);
    }],
    'credential field' => [function (array &$m): void {
        $m['models'][0]['api_key'] = 'do-not-print';
    }],
    'unknown task' => [function (array &$m): void {
        $m['tasks'][0]['task_type'] = 'FREE_CHAT';
    }],
    'wrong model capability type' => [function (array &$m): void {
        $m['models'][0]['accepts_images'] = 'false';
    }],
    'zero output' => [function (array &$m): void {
        $m['tasks'][0]['max_output_tokens'] = 0;
    }],
    'negative output' => [function (array &$m): void {
        $m['models'][0]['max_output_tokens'] = -1;
    }],
    'float output' => [function (array &$m): void {
        $m['models'][0]['max_output_tokens'] = 1.5;
    }],
    'numeric string output' => [function (array &$m): void {
        $m['models'][0]['max_output_tokens'] = '4096';
    }],
    'overflow output' => [function (array &$m): void {
        $m['models'][0]['max_output_tokens'] = 2147483648;
    }],
    'blank instructions' => [function (array &$m): void {
        $m['instructions'][0]['body'] = " \n\t";
    }],
    'nul instructions' => [function (array &$m): void {
        $m['instructions'][0]['body'] = "test\0body";
    }],
    'oversized instructions' => [function (array &$m): void {
        $m['instructions'][0]['body'] = str_repeat('x', 100001);
    }],
    'bad identifier' => [function (array &$m): void {
        $m['models'][0]['key'] = 'has spaces';
    }],
    'identifier overflow' => [function (array &$m): void {
        $m['tasks'][0]['version'] = str_repeat('x', 129);
    }],
    'object instead of list' => [function (array &$m): void {
        $m['models'] = (object) $m['models'];
    }],
    'list instead of record' => [function (array &$m): void {
        $m['models'] = [[]];
    }],
    'too many records' => [function (array &$m): void {
        $m['models'] = array_fill(0, 101, $m['models'][0]);
    }],
    'empty object instead of list' => [function (array &$m): void {
        $m['tasks'] = new stdClass();
    }],
]);

it('rejects broken JSON and oversized input', function (string $json): void {
    expect(fn() => RegistryManifest::fromJson($json))->toThrow(Exception::class);
})->with([
    'broken JSON' => ['{'], 'array root' => ['[]'], 'null root' => ['null'], 'string root' => ['"text"'],
    'object collection' => ['{"schema_version":"ai-registry/v1","models":{},"instructions":[],"tasks":[]}'],
    'size limit' => [str_repeat(' ', 2000001)],
]);

it('protects immutable records at the database boundary', function (string $table, string $operation): void {
    aiRegistryImport(aiRegistryFixture());
    expect(fn() => DB::transaction(function () use ($table, $operation): void {
        if ($operation === 'update') {
            DB::table($table)->update(['created_at' => now()]);
        } else {
            DB::table($table)->delete();
        }
    }))->toThrow(QueryException::class);
    $this->assertDatabaseCount($table, 1);
})->with(['ai_models', 'ai_instruction_versions', 'ai_task_versions'])->with(['update', 'delete']);

it('checks instruction digest and task boundaries even for direct SQL inserts', function (string $violation): void {
    aiRegistryImport(aiRegistryFixture());
    expect(fn() => DB::transaction(function () use ($violation): void {
        if ($violation === 'digest') {
            DB::table('ai_instruction_versions')->insert([
                'task_type' => 'DAILY_RECOMMENDATION', 'version' => 'forged', 'body' => 'Test.',
                'sha256' => str_repeat('0', 64), 'created_at' => now(),
            ]);
            return;
        }
        $row = (array) DB::table('ai_task_versions')->first();
        $row['version'] = 'invalid';
        if ($violation === 'task') {
            $row['task_type'] = 'PHOTO_ANALYSIS';
        } elseif ($violation === 'limit') {
            $row['max_output_tokens'] = 4097;
        } else {
            $row['max_output_tokens'] = 4097;
            $row['model_max_output_tokens'] = 5000;
        }
        DB::table('ai_task_versions')->insert($row);
    }))->toThrow(QueryException::class);
})->with(['digest', 'task', 'limit', 'forged-model-limit']);

it('imports through the operator command and lists metadata without instruction bodies', function (): void {
    $file = storage_path('framework/testing-ai-' . Str::uuid() . '.json');
    $manifest = aiRegistryFixture();
    file_put_contents($file, json_encode($manifest, JSON_THROW_ON_ERROR));
    try {
        $this->artisan('ai:registry:import', ['file' => $file])->assertSuccessful();
        $this->artisan('ai:registry:import', ['file' => $file])->assertSuccessful();
        $this->artisan('ai:registry:list')->expectsOutputToContain('daily/v1')
            ->doesntExpectOutputToContain('Test fixture only')->assertSuccessful();
        $manifest['instructions'][0]['body'] = 'do-not-print-sensitive-fixture';
        file_put_contents($file, json_encode($manifest, JSON_THROW_ON_ERROR));
        $this->artisan('ai:registry:import', ['file' => $file])
            ->doesntExpectOutputToContain('do-not-print-sensitive-fixture')->assertFailed();
    } finally {
        unlink($file);
    }
    $this->artisan('ai:registry:import', ['file' => '/missing-ai-manifest'])->assertFailed();
    Http::assertNothingSent();
});

it('audits newly registered identities once without prompt bodies and rolls back failed audit', function (): void {
    aiRegistryImport(aiRegistryFixture());
    aiRegistryImport(aiRegistryFixture());
    $audit = DB::table('audit_logs')->where('action', 'ai.registry.revision_registered')->get();
    expect($audit)->toHaveCount(3);
    foreach ($audit as $row) {
        expect($row->context)->not->toContain('Test fixture only')->not->toContain('body');
    }
    $manifest = aiRegistryFixture();
    $manifest['models'][0]['key'] = 'audit-failure';
    $manifest['instructions'] = [];
    $manifest['tasks'] = [];
    $logger = Mockery::mock(App\Shared\Contracts\Audit\AuditTrail::class);
    $logger->shouldReceive('record')->once()->andThrow(new RuntimeException('Test audit failure.'));
    $registry = new TaskRegistry(DB::connection(), $logger);
    expect(fn() => $registry->import(RegistryManifest::fromJson(json_encode($manifest, JSON_THROW_ON_ERROR))))->toThrow(RuntimeException::class);
    $this->assertDatabaseCount('ai_models', 1);
});

it('lists model and instruction revisions before they are assigned to a task', function (): void {
    $manifest = aiRegistryFixture();
    $manifest['tasks'] = [];
    aiRegistryImport($manifest);
    $this->artisan('ai:registry:list')->expectsOutputToContain('test-model-2026-12-01')
        ->expectsOutputToContain('instructions/v1')->doesntExpectOutputToContain('Test fixture only')->assertSuccessful();
    expect(fn() => app(AiTaskRegistry::class)->resolve(AiTaskType::DailyRecommendation, 'daily/v1'))->toThrow(AiConfigurationUnavailable::class);
});
