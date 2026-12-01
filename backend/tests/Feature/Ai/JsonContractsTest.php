<?php

declare(strict_types=1);

use App\Modules\Ai\Application\JsonContracts;
use App\Modules\Ai\Application\TaskRegistry;
use App\Modules\Ai\Domain\RegistryManifest;
use App\Modules\Ai\Infrastructure\JsonSchema\ContractSchemas;
use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiContractDirection;
use App\Shared\Contracts\Ai\AiContractViolation;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Tests\Support\AiContractFixture as Fixture;

beforeEach(function (): void {
    $this->contracts = app(AiJsonContracts::class);
});

it('validates and exports an exact input and output contract for each of the ten tasks', function (AiTaskType $task): void {
    $configuration = Fixture::configuration($task);
    expect($this->contracts->input($configuration, Fixture::json(Fixture::input($task)))->task_type)->toBe($task->value)
        ->and($this->contracts->output($configuration, Fixture::json(Fixture::output($task)))->task_type)->toBe($task->value);
    foreach ([AiContractDirection::Input, AiContractDirection::Output] as $direction) {
        $schema = json_decode($this->contracts->schema($task, $direction, 'ai-' . $direction->value . '/v1'), flags: JSON_THROW_ON_ERROR);
        expect($schema->properties->task_type->const)->toBe($task->value)
            ->and($schema->{'$schema'})->toBe('https://json-schema.org/draft/2020-12/schema')
            ->and($schema->additionalProperties)->toBeFalse();
    }
    Http::assertNothingSent();
})->with(AiTaskType::cases());

it('requires every input envelope field', function (string $field): void {
    $input = Fixture::input();
    unset($input[$field]);
    expect(fn() => $this->contracts->input(Fixture::configuration(), Fixture::json($input)))->toThrow(AiContractViolation::class);
})->with(['schema_version', 'task_type', 'language', 'facts', 'relevant_history', 'tackle', 'constraints', 'photos']);

it('requires every output envelope field', function (string $field): void {
    $output = Fixture::output();
    unset($output[$field]);
    expect(fn() => $this->contracts->output(Fixture::configuration(), Fixture::json($output)))->toThrow(AiContractViolation::class);
})->with(['schema_version', 'task_type', 'status', 'data_quality', 'recommendations', 'missing_data', 'valid_until']);

it('requires every recommendation field', function (string $field): void {
    $output = Fixture::output();
    unset($output['recommendations'][0][$field]);
    expect(fn() => $this->contracts->output(Fixture::configuration(), Fixture::json($output)))->toThrow(AiContractViolation::class);
})->with(['id', 'title', 'reason', 'confidence', 'source_ids', 'tackle_ids', 'zone_ids', 'warnings']);

it('rejects malformed input without repairing or filling missing values', function (Closure $change): void {
    $input = Fixture::input();
    $change($input);
    expect(fn() => $this->contracts->input(Fixture::configuration(), Fixture::json($input)))->toThrow(AiContractViolation::class);
})->with([
    'unknown version' => [function (array &$d): void {
        $d['schema_version'] = 'ai-input/v2';
    }],
    'wrong task' => [function (array &$d): void {
        $d['task_type'] = 'SESSION_SUMMARY';
    }],
    'unknown task' => [function (array &$d): void {
        $d['task_type'] = 'FREE_CHAT';
    }],
    'unknown field' => [function (array &$d): void {
        $d['email'] = 'do-not-log@example.test';
    }],
    'invalid language' => [function (array &$d): void {
        $d['language'] = 'not a language';
    }],
    'array facts' => [function (array &$d): void {
        $d['facts'] = [];
    }],
    'missing fact source version' => [function (array &$d): void {
        unset($d['facts']['schema']);
    }],
    'unknown fact source version' => [function (array &$d): void {
        $d['facts']['schema'] = 'unknown/v1';
    }],
    'generic facts for daily task' => [function (array &$d): void {
        $d['facts']['schema'] = 'ai-facts/v1';
    }],
    'bad calendar day' => [function (array &$d): void {
        $d['facts']['date'] = '2026-02-31';
    }],
    'timezone missing from instant' => [function (array &$d): void {
        $d['facts']['collected_at'] = '2026-12-01T12:00:00';
    }],
    'bad waterbody UUID' => [function (array &$d): void {
        $d['facts']['waterbody_id'] = 'not-a-uuid';
    }],
    'missing daily context' => [function (array &$d): void {
        unset($d['facts']['period']);
    }],
    'fact metadata extension' => [function (array &$d): void {
        $d['facts']['sections']['regulations']['extra'] = true;
    }],
    'missing fact with fabricated data' => [function (array &$d): void {
        $d['facts']['sections']['regulations']['data'] = (object) ['allowed' => true];
    }],
    'missing fact with sources' => [function (array &$d): void {
        $d['facts']['sections']['regulations']['sources'] = [['id' => 'fabricated']];
    }],
    'missing fact without reason' => [function (array &$d): void {
        $d['facts']['sections']['regulations']['reason'] = null;
    }],
    'stale without expiry' => [function (array &$d): void {
        $d['facts']['sections']['regulations']['stale'] = true;
    }],
    'array instead of history object' => [function (array &$d): void {
        $d['relevant_history'] = [[]];
    }],
    'too much history' => [function (array &$d): void {
        $d['relevant_history'] = array_fill(0, 101, ['id' => 'x', 'data' => new stdClass(), 'source_ids' => []]);
    }],
    'photo URL is not an authorised media reference' => [function (array &$d): void {
        $d['photos'] = [['url' => 'https://example.test/private-photo']];
    }],
    'unsupported photo type' => [function (array &$d): void {
        $d['photos'] = [['id' => Fixture::ID, 'media_type' => 'video/mp4', 'sha256' => str_repeat('a', 64)]];
    }],
    'bad photo digest' => [function (array &$d): void {
        $d['photos'] = [['id' => Fixture::ID, 'media_type' => 'image/jpeg', 'sha256' => 'invalid']];
    }],
    'duplicate gaps' => [function (array &$d): void {
        $d['facts']['gaps'][] = 'regulations';
    }],
]);

it('rejects malformed outputs including task substitution and invalid confidence values', function (Closure $change): void {
    $output = Fixture::output();
    $change($output);
    expect(fn() => $this->contracts->output(Fixture::configuration(), Fixture::json($output)))->toThrow(AiContractViolation::class);
})->with([
    'wrong task' => [function (array &$d): void {
        $d['task_type'] = 'FISH_RECOGNITION';
    }],
    'wrong version' => [function (array &$d): void {
        $d['schema_version'] = 'ai-output/v2';
    }],
    'extra field' => [function (array &$d): void {
        $d['invented_index'] = 90;
    }],
    'extra recommendation field' => [function (array &$d): void {
        $d['recommendations'][0]['depth_m'] = 3;
    }],
    'unknown status' => [function (array &$d): void {
        $d['status'] = 'probably_ok';
    }],
    'unknown data quality' => [function (array &$d): void {
        $d['data_quality'] = 100;
    }],
    'confidence above one' => [function (array &$d): void {
        $d['recommendations'][0]['confidence'] = 1.01;
    }],
    'negative confidence' => [function (array &$d): void {
        $d['recommendations'][0]['confidence'] = -0.01;
    }],
    'numeric string confidence' => [function (array &$d): void {
        $d['recommendations'][0]['confidence'] = '0.5';
    }],
    'boolean confidence' => [function (array &$d): void {
        $d['recommendations'][0]['confidence'] = true;
    }],
    'blank title' => [function (array &$d): void {
        $d['recommendations'][0]['title'] = " \n\t";
    }],
    'oversized reason' => [function (array &$d): void {
        $d['recommendations'][0]['reason'] = str_repeat('x', 16001);
    }],
    'object instead of recommendations list' => [function (array &$d): void {
        $d['recommendations'] = new stdClass();
    }],
    'duplicate source references' => [function (array &$d): void {
        $d['recommendations'][0]['source_ids'] = ['source', 'source'];
    }],
    'bad tackle id' => [function (array &$d): void {
        $d['recommendations'][0]['tackle_ids'] = ['not-a-uuid'];
    }],
    'bad zone id' => [function (array &$d): void {
        $d['recommendations'][0]['zone_ids'] = ['not-a-uuid'];
    }],
    'invalid expiry date' => [function (array &$d): void {
        $d['valid_until'] = '2026-02-31T12:00:00Z';
    }],
    'expiry without offset' => [function (array &$d): void {
        $d['valid_until'] = '2026-12-01T12:00:00';
    }],
]);

it('accepts the approved confidence range including unknown without coercion', function (int|float|null $confidence): void {
    $output = Fixture::output();
    $output['recommendations'][0]['confidence'] = $confidence;
    $result = $this->contracts->output(Fixture::configuration(), Fixture::json($output));
    expect($result->recommendations[0]->confidence)->toBe($confidence);
})->with([null, 0, 0.5, 1]);

it('accepts every approved status and quality without inventing thresholds', function (string $status, string $quality): void {
    $output = Fixture::output();
    $output['status'] = $status;
    $output['data_quality'] = $quality;
    $output['recommendations'] = [];
    $output['valid_until'] = '2026-12-01T15:00:00+02:00';
    expect($this->contracts->output(Fixture::configuration(), Fixture::json($output))->status)->toBe($status);
})->with(['ok', 'partial', 'unavailable'])->with(['complete', 'partial', 'insufficient']);

it('rejects invalid JSON and excessive payloads using a safe exception', function (string $json): void {
    foreach ([AiContractDirection::Input, AiContractDirection::Output] as $direction) {
        try {
            $this->contracts->{$direction->value}(Fixture::configuration(), $json);
            test()->fail('Invalid JSON was accepted.');
        } catch (AiContractViolation $error) {
            expect($error->direction)->toBe($direction)
                ->and($error->getMessage())->toBe('AI JSON contract validation failed.')
                ->and($error->getPrevious())->toBeNull();
        }
    }
})->with([
    'broken' => ['{"private":"do-not-log"'], 'root array' => ['[]'], 'root scalar' => ['true'],
    'null' => ['null'], 'markdown' => ['```json\n{}\n```'], 'trailing prose' => ['{} done'],
    'invalid UTF-8' => ["{\"private\":\"\xff\"}"], 'non-finite number' => ['{"private":1e400}'],
    'too large' => [str_repeat(' ', 2000001)],
    'too deep' => [str_repeat('{"a":', 70) . '0' . str_repeat('}', 70)],
]);

it('never interprets schema-looking fields inside source data or mutates a caller document', function (): void {
    $input = Fixture::input();
    $input['facts']['sections']['weather'] = [
        'status' => 'available', 'data' => (object) ['$ref' => 'file:///etc/passwd', '$schema' => 'https://example.test/not-a-schema'],
        'sources' => [['id' => 'test-source', 'attribution' => 'Test fixture']], 'reason' => null,
        'expires_at' => '2026-12-01T16:00:00Z', 'stale' => false,
    ];
    $input['photos'] = [['id' => Fixture::ID, 'media_type' => 'image/webp', 'sha256' => str_repeat('a', 64)]];
    $before = Fixture::json($input);
    $data = $this->contracts->input(Fixture::configuration(), $before);
    expect($data->facts->sections->weather->data->{'$ref'})->toBe('file:///etc/passwd')
        ->and(Fixture::json($input))->toBe($before);
    $data->facts->sections->weather->data->{'$ref'} = 'changed';
    expect($this->contracts->input(Fixture::configuration(), $before)->facts->sections->weather->data->{'$ref'})->toBe('file:///etc/passwd');
    Http::assertNothingSent();
});

it('rejects unavailable schema versions, reversed directions and URI-like versions without fallback', function (string $input, string $output): void {
    $configuration = Fixture::configuration(input: $input, output: $output);
    if ($input !== 'ai-input/v1') {
        expect(fn() => $this->contracts->input($configuration, Fixture::json(Fixture::input())))->toThrow(AiConfigurationUnavailable::class);
    }
    if ($output !== 'ai-output/v1') {
        expect(fn() => $this->contracts->output($configuration, Fixture::json(Fixture::output())))->toThrow(AiConfigurationUnavailable::class);
    }
    Http::assertNothingSent();
})->with([
    ['ai-input/v2', 'ai-output/v3'], ['ai-output/v1', 'ai-input/v1'],
    ['https://example.test/schema', 'file:///etc/passwd'], ['../ai-input/v1', 'ai-output/v1'],
]);

it('rejects modified or missing bundled schemas instead of validating against altered content', function (): void {
    $directory = storage_path('framework/ai-schema-' . Str::uuid());
    mkdir($directory);
    try {
        $contracts = new JsonContracts(new ContractSchemas($directory));
        expect(fn() => $contracts->schema(AiTaskType::DailyRecommendation, AiContractDirection::Input, 'ai-input/v1'))->toThrow(AiConfigurationUnavailable::class);
        file_put_contents($directory . '/ai-input.v1.json', '{"type":"object"}');
        expect(fn() => $contracts->input(Fixture::configuration(), Fixture::json(Fixture::input())))->toThrow(AiConfigurationUnavailable::class);
    } finally {
        if (is_file($directory . '/ai-input.v1.json')) {
            unlink($directory . '/ai-input.v1.json');
        }
        rmdir($directory);
    }
});

it('does not share mutable schema exports or confuse cached task versions', function (): void {
    $schema = json_decode($this->contracts->schema(AiTaskType::DailyRecommendation, AiContractDirection::Input, 'ai-input/v1'), flags: JSON_THROW_ON_ERROR);
    $schema->properties->task_type = true;
    $again = json_decode($this->contracts->schema(AiTaskType::DailyRecommendation, AiContractDirection::Input, 'ai-input/v1'), flags: JSON_THROW_ON_ERROR);
    expect($again->properties->task_type->const)->toBe('DAILY_RECOMMENDATION');
    $this->contracts->output(Fixture::configuration(AiTaskType::SessionSummary), Fixture::json(Fixture::output(AiTaskType::SessionSummary)));
    expect(fn() => $this->contracts->output(Fixture::configuration(), Fixture::json(Fixture::output(AiTaskType::SessionSummary))))->toThrow(AiContractViolation::class);
});

it('rolls back a registry import that references unsupported contract versions', function (string $field, string $version): void {
    $manifest = [
        'schema_version' => 'ai-registry/v1',
        'models' => [['key' => 'test-v1', 'provider' => 'test', 'remote_model' => 'test', 'accepts_images' => false, 'max_output_tokens' => 4096]],
        'instructions' => [['task_type' => 'DAILY_RECOMMENDATION', 'version' => 'v1', 'body' => 'Test.']],
        'tasks' => [['task_type' => 'DAILY_RECOMMENDATION', 'version' => 'v1', 'model_key' => 'test-v1',
            'instruction_version' => 'v1', 'input_contract_version' => 'ai-input/v1', 'output_contract_version' => 'ai-output/v1', 'max_output_tokens' => 1024]],
    ];
    $manifest['tasks'][0][$field] = $version;
    expect(fn() => app(TaskRegistry::class)->import(RegistryManifest::fromJson(Fixture::json($manifest))))->toThrow(AiConfigurationUnavailable::class);
    $this->assertDatabaseCount('ai_models', 0);
    $this->assertDatabaseCount('ai_instruction_versions', 0);
    $this->assertDatabaseCount('ai_task_versions', 0);
    expect(DB::table('audit_logs')->where('action', 'ai.registry.revision_registered')->count())->toBe(0);
})->with([
    ['input_contract_version', 'unknown/v1'], ['output_contract_version', 'unknown/v1'],
    ['input_contract_version', 'ai-output/v1'], ['output_contract_version', 'ai-input/v1'],
]);

it('exports task-specific schemas through the console without a configured provider', function (): void {
    $this->assertDatabaseCount('ai_models', 0);
    foreach ([AiContractDirection::Input, AiContractDirection::Output] as $direction) {
        expect(Artisan::call('ai:contract:export', ['task' => 'DAILY_RECOMMENDATION', 'direction' => $direction->value,
            'version' => 'ai-' . $direction->value . '/v1']))->toBe(0);
        $schema = json_decode(Artisan::output(), flags: JSON_THROW_ON_ERROR);
        expect($schema->properties->task_type->const)->toBe('DAILY_RECOMMENDATION');
    }
    foreach ([['FREE_CHAT', 'input', 'ai-input/v1'], ['DAILY_RECOMMENDATION', 'wrong', 'ai-input/v1'],
        ['DAILY_RECOMMENDATION', 'output', 'ai-input/v1']] as [$task, $direction, $version]) {
        expect(Artisan::call('ai:contract:export', compact('task', 'direction', 'version')))->toBe(1);
    }
    Http::assertNothingSent();
});

it('refuses to resolve legacy database revisions whose contract labels are unavailable', function (): void {
    $manifest = [
        'schema_version' => 'ai-registry/v1',
        'models' => [['key' => 'legacy-model', 'provider' => 'test', 'remote_model' => 'test', 'accepts_images' => false, 'max_output_tokens' => 4096]],
        'instructions' => [['task_type' => 'DAILY_RECOMMENDATION', 'version' => 'v1', 'body' => 'Test.']],
        'tasks' => [],
    ];
    app(TaskRegistry::class)->import(RegistryManifest::fromJson(Fixture::json($manifest)));
    DB::table('ai_task_versions')->insert([
        'task_type' => 'DAILY_RECOMMENDATION', 'version' => 'legacy/v1', 'model_key' => 'legacy-model',
        'model_max_output_tokens' => 4096, 'instruction_version' => 'v1', 'input_contract_version' => 'input/v1',
        'output_contract_version' => 'output/v1', 'max_output_tokens' => 1024, 'created_at' => now(),
    ]);
    expect(fn() => app(TaskRegistry::class)->resolve(AiTaskType::DailyRecommendation, 'legacy/v1'))->toThrow(AiConfigurationUnavailable::class);
});
