<?php

declare(strict_types=1);

use App\Modules\Admin\Domain\Enums\AdminRole;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Database\QueryException;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;

require_once __DIR__ . '/helpers.php';

it('admits only Super Admin to every AI read and mutation surface', function (AdminRole $role): void {
    adminSignIn($this, makeAdmin([$role]));
    foreach (['metadata', 'models', 'instructions', 'task-configurations', 'budget', 'usage?from=2026-12-01&until=2026-12-02'] as $path) {
        $this->getJson('/admin-api/v1/ai/' . $path)->assertForbidden();
    }
    foreach (['models', 'instructions', 'task-configurations', 'budget/control'] as $path) {
        $this->postJson('/admin-api/v1/ai/' . $path, [])->assertForbidden();
    }
    $this->putJson('/admin-api/v1/ai/budget', [])->assertForbidden();
    Http::assertNothingSent();
})->with([AdminRole::Support, AdminRole::Moderator, AdminRole::DataManager, AdminRole::Finance, AdminRole::TechnicalAdministrator]);

it('publishes only registered provider availability and pinned contract versions without secrets', function (): void {
    adminSignIn($this, makeAdmin());
    config(['ai.providers.openai.enabled' => false, 'ai.providers.openai.api_key' => 'SECRET_CANARY']);
    $response = $this->getJson('/admin-api/v1/ai/metadata')->assertOk()->assertHeader('Cache-Control', 'no-store, private')
        ->assertJsonCount(10, 'data.task_types')->assertJsonPath('data.runtime.provider_activation_editable', false);
    expect($response->getContent())->not->toContain('SECRET_CANARY', 'api_key');
    $contracts = collect($response->json('data.contracts'))->keyBy('task_type');
    expect($contracts[AiTaskType::SessionSummary->value]['input_versions'])->toBe(['ai-input/v1'])
        ->and($contracts[AiTaskType::WaterbodyAnalysis->value]['output_versions'])->toContain('ai-ranking-output/v1');
    $this->getJson('/admin-api/v1/ai/models?api_key=SECRET_CANARY')->assertStatus(422);
    Http::assertNothingSent();
});

it('appends immutable models instructions and task configurations without activation', function (): void {
    adminSignIn($this, makeAdmin());
    $model = ['key' => 'admin-fixture', 'provider' => 'openai', 'remote_model' => 'explicit-fixture', 'accepts_images' => false, 'max_output_tokens' => 1000, 'reason' => 'Synthetic registration'];
    $this->postJson('/admin-api/v1/ai/models', $model)->assertCreated()->assertJsonPath('data.key', 'admin-fixture');
    $this->postJson('/admin-api/v1/ai/models', $model)->assertOk();
    $this->postJson('/admin-api/v1/ai/models', [...$model, 'max_output_tokens' => 1001])->assertConflict();
    $body = " \r\nExact immutable UTF-8 instruction: риба.\n ";
    $instruction = ['task_type' => 'SESSION_SUMMARY', 'version' => 'admin/v1', 'body' => $body, 'reason' => 'Synthetic instruction'];
    $this->postJson('/admin-api/v1/ai/instructions', $instruction)->assertCreated()->assertJsonPath('data.body', $body)->assertJsonPath('data.sha256', hash('sha256', $body));
    $this->getJson('/admin-api/v1/ai/instructions/show?' . http_build_query(['task_type' => 'SESSION_SUMMARY', 'version' => 'admin/v1']))->assertOk()->assertHeader('Cache-Control', 'no-store, private')->assertJsonPath('data.body', $body);
    $this->getJson('/admin-api/v1/ai/instructions')->assertOk()->assertJsonMissingPath('data.0.body');
    $task = ['task_type' => 'SESSION_SUMMARY', 'version' => 'admin/v1', 'model_key' => 'admin-fixture', 'instruction_version' => 'admin/v1', 'input_contract_version' => 'ai-input/v1', 'output_contract_version' => 'ai-output/v2', 'max_output_tokens' => 500, 'reason' => 'Synthetic configuration'];
    $this->postJson('/admin-api/v1/ai/task-configurations', $task)->assertCreated()->assertJsonPath('data.max_output_tokens', 500);
    $this->postJson('/admin-api/v1/ai/task-configurations', [...$task, 'version' => 'bad-contract/v1', 'input_contract_version' => 'unknown'])->assertStatus(422);
    $this->postJson('/admin-api/v1/ai/models', [...$model, 'api_key' => 'SECRET_CANARY'])->assertStatus(422);
    expect(json_encode(DB::table('audit_logs')->where('action', 'ai.registry.revision_registered')->get()))->not->toContain($body);
    $context = json_decode(DB::table('audit_logs')->where('action', 'ai.registry.revision_registered')->first()->context, true);
    expect($context['channel'])->toBe('admin')->and($context['reason'])->toBe('Synthetic registration');
    expect(config('ai.routes'))->toBe([]);
    Http::assertNothingSent();
});

it('does not expose raw instruction SQL bindings when storage fails', function (): void {
    adminSignIn($this, makeAdmin());
    DB::listen(function ($event): void {
        if (str_contains($event->sql, 'insert into "ai_instruction_versions"')) {
            throw new QueryException('pgsql', 'SQL WITH SECRET_CANARY', ['PROMPT_CANARY'], new PDOException('storage failure', 8006));
        }
    });
    $response = $this->postJson('/admin-api/v1/ai/instructions', ['task_type' => 'SESSION_SUMMARY', 'version' => 'failure/v1', 'body' => 'PROMPT_CANARY', 'reason' => 'Failure fixture'])->assertStatus(503);
    expect($response->getContent())->not->toContain('CANARY', 'SQL WITH', 'storage failure');
    expect(DB::table('ai_instruction_versions')->where('version', 'failure/v1')->exists())->toBeFalse();
});

it('shows current budget configuration and aggregate usage without private generation records', function (): void {
    adminSignIn($this, makeAdmin());
    $this->getJson('/admin-api/v1/ai/budget')->assertOk()->assertJsonPath('data.version', 0)->assertJsonPath('data.source', 'config')->assertJsonPath('data.settings.enabled', false)->assertJsonPath('data.status.control.version', 0);
    $this->getJson('/admin-api/v1/ai/usage?from=2026-12-01&until=2026-12-02')->assertOk()->assertJsonPath('data.calls_by_task_provider', [])->assertJsonPath('data.costs_by_task_provider', []);
    $this->getJson('/admin-api/v1/ai/usage?from=2026-12-02&until=2026-12-01')->assertStatus(422);
    Http::assertNothingSent();
});
