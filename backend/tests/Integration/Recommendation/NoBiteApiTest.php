<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Generation\ModelAdapters;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\FishingSessions\Application\FishingHistory;
use App\Modules\FishingSessions\Application\NoBite\NoBiteHandler;
use App\Modules\Quota\Application\QuotaService;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiModelReply;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\FishingHistory\ActiveFishingAdvice;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Contracts\Quota\QuotaState;
use App\Shared\Infrastructure\Operations\Operation;
use App\Shared\Infrastructure\Operations\OperationService;
use App\Shared\Infrastructure\Operations\RunOperation;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Str;
use Tests\Support\AiContractFixture as Fixture;
use Tests\Support\AiGatewayAdapter;
use Tests\Support\AiGatewayFixture as GatewayFixture;

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-04T12:00:00Z');
    Http::preventStrayRequests();
    Queue::fake();
    $this->wire = json_decode(file_get_contents(base_path('tests/Fixtures/fishing-sync-v1.json')), true, flags: JSON_THROW_ON_ERROR);
    $this->owner = User::factory()->create(['id' => $this->wire['owner_id']]);
    app(FishingHistory::class)->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session']);
    $this->headers = bearer($this->postJson('/api/v1/auth/login', ['email' => $this->owner->email, 'password' => 'password', 'device' => device()])->json('data.access_token'));
    $this->headers['Idempotency-Key'] = (string) Str::uuid();
    $this->url = '/api/v1/sessions/' . $this->wire['session_id'] . '/no-bite';
    $manifest = GatewayFixture::manifest(AiTaskType::NoBiteAnalysis);
    foreach ($manifest['tasks'] as &$task) {
        $task['input_contract_version'] = ActiveFishingAdvice::INPUT;
    }
    unset($task);
    GatewayFixture::register($manifest);
    config(['ai.routes.NO_BITE_ANALYSIS' => GatewayFixture::policy(), 'no_bite.enabled' => true]);
    app(QuotaService::class)->allocate((string) Str::uuid(), $this->owner->id, NoBiteHandler::TYPE, 5, new DateTimeImmutable('2026-12-04Z'), new DateTimeImmutable('2026-12-05Z'));
    $this->mutate = false;
    $reply = function (AiModelCall $call): AiModelReply {
        $input = json_decode($call->inputJson, true, flags: JSON_THROW_ON_ERROR);
        expect($input['schema_version'])->toBe(ActiveFishingAdvice::DISCLOSURE);
        expect($call->inputJson)->not->toContain($this->wire['session_id'], 'Synthetic offline fishing place', 'session_reference');
        if ($this->mutate) {
            DB::table('fishing_sessions')->where('id', $this->wire['session_id'])->update(['deleted' => true]);
        }
        $output = Fixture::output(AiTaskType::NoBiteAnalysis);
        $output['schema_version'] = 'ai-output/v2';
        $output['fact_claims'] = [];
        $output['recommendations'][0]['fact_claim_ids'] = [];
        $output['missing_data'] = $input['facts']['gaps'];
        return new AiModelReply(Fixture::json($output));
    };
    $this->primary = new AiGatewayAdapter('fixture-primary', $reply);
    $this->fallback = new AiGatewayAdapter('fixture-fallback', $reply);
    app()->instance(ModelAdapters::class, new ModelAdapters([$this->primary, $this->fallback]));
});
afterEach(function (): void {
    CarbonImmutable::setTestNow();
});

it('uses one explicit durable intent charges once and serves encrypted dated results for free', function (): void {
    $id = $this->postJson($this->url, ['language' => 'ru'], $this->headers)->assertAccepted()->json('data.id');
    $this->postJson($this->url, ['language' => 'ru'], $this->headers)->assertAccepted()->assertJsonPath('data.id', $id);
    expect(DB::table('no_bite_inputs')->count())->toBe(1)
        ->and(DB::table('no_bite_inputs')->value('input_ciphertext'))->not->toContain('registered_bite_marks', 'Synthetic');
    (new RunOperation($id))->handle(app(OperationService::class));
    expect(Operation::query()->findOrFail($id)->status)->toBe(OperationStatus::Succeeded)
        ->and(app(QuotaService::class)->reservation($this->owner->id, $id)->state)->toBe(QuotaState::Committed);
    $this->getJson('/api/v1/operations/' . $id, $this->headers)->assertOk()->assertJsonPath('data.result.quota_units', 1)
        ->assertJsonPath('data.result.recommendation.task_type', 'NO_BITE_ANALYSIS');
    $session = $this->wire['session'];
    $session['session']['ended_at'] = '2026-12-04T12:00:00Z';
    app(FishingHistory::class)->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], 1, $session);
    $this->getJson('/api/v1/operations/' . $id, $this->headers)->assertOk();
    $this->postJson($this->url, ['language' => 'ru'], [...$this->headers, 'Idempotency-Key' => (string) Str::uuid()])->assertConflict();
    expect($this->primary->calls)->toHaveCount(1)->and($this->fallback->calls)->toHaveCount(0);
    Http::assertNothingSent();
});

it('carries the selected target into follow-up advice', function (): void {
    $request = ['language' => 'ru', 'context' => ['target_species' => 'Perca fluviatilis']];
    $id = $this->postJson($this->url, $request, $this->headers)->assertAccepted()->json('data.id');
    $this->postJson($this->url, ['language' => 'ru', 'context' => ['target_species' => 'Esox lucius']], $this->headers)->assertUnprocessable();
    (new RunOperation($id))->handle(app(OperationService::class));
    expect(Operation::query()->findOrFail($id)->status)->toBe(OperationStatus::Succeeded);
    $wire = json_decode($this->primary->calls[0]->inputJson, true, flags: JSON_THROW_ON_ERROR);
    expect($wire['facts']['sections']['session']['data']['target_species'])->toBe('Perca fluviatilis');
});

it('rejects another owner completed sessions disabled calls extra fields and changed idempotency scope', function (): void {
    $this->postJson('/api/v1/sessions/' . Str::uuid() . '/no-bite', ['language' => 'ru'], $this->headers)->assertNotFound();
    $this->postJson($this->url, ['language' => 'ru', 'automatic' => true], $this->headers)->assertUnprocessable();
    $other = User::factory()->create();
    $otherHeaders = bearer($this->postJson('/api/v1/auth/login', ['email' => $other->email, 'password' => 'password', 'device' => device()])->json('data.access_token'));
    $this->postJson($this->url, ['language' => 'ru'], [...$otherHeaders, 'Idempotency-Key' => (string) Str::uuid()])->assertNotFound();
    $this->postJson($this->url, ['language' => 'ru'], [])->assertUnauthorized();
    $id = $this->postJson($this->url, ['language' => 'ru'], $this->headers)->assertAccepted()->json('data.id');
    $this->postJson($this->url, ['language' => 'en'], $this->headers)->assertUnprocessable();
    $this->postJson($this->url, ['language' => 'ru', 'context' => ['waterbody_id' => null, 'selected_point' => null]], $this->headers)->assertUnprocessable();
    config(['no_bite.enabled' => false]);
    $this->postJson($this->url, ['language' => 'ru'], $this->headers)->assertAccepted()->assertJsonPath('data.id', $id);
    $headers = [...$this->headers, 'Idempotency-Key' => (string) Str::uuid()];
    $this->postJson($this->url, ['language' => 'ru'], $headers)->assertStatus(503);
    expect($this->primary->calls)->toHaveCount(0);
});

it('rejects changed session state after model latency and releases the quota', function (): void {
    $id = $this->postJson($this->url, ['language' => 'ru'], $this->headers)->assertAccepted()->json('data.id');
    $this->mutate = true;
    (new RunOperation($id))->handle(app(OperationService::class));
    expect(Operation::query()->findOrFail($id)->status)->toBe(OperationStatus::Failed)
        ->and(app(QuotaService::class)->reservation($this->owner->id, $id)->state)->toBe(QuotaState::Released)
        ->and($this->primary->calls)->toHaveCount(1)->and($this->fallback->calls)->toHaveCount(0);
});

it('rejects an altered input binding or expired queued forecast before calling a model', function (bool $expired): void {
    $id = $this->postJson($this->url, ['language' => 'ru'], $this->headers)->assertAccepted()->json('data.id');
    $encryption = app(Illuminate\Contracts\Encryption\Encrypter::class);
    $cipher = DB::table('no_bite_inputs')->where('operation_id', $id)->value('input_ciphertext');
    $input = json_decode($encryption->decrypt($cipher, false), true, flags: JSON_THROW_ON_ERROR);
    if ($expired) {
        $input['facts']['sections']['weather'] = ['status' => 'available', 'data' => ['hours' => []],
            'sources' => [['id' => 'fixture-weather', 'expires_at' => '2026-12-04T12:01:00Z']],
            'reason' => null, 'expires_at' => '2026-12-04T12:01:00Z', 'stale' => false];
        $input['facts']['gaps'] = array_values(array_diff($input['facts']['gaps'], ['weather']));
        CarbonImmutable::setTestNow('2026-12-04T12:02:00Z');
    } else {
        $input['language'] = 'en';
    }
    DB::table('no_bite_inputs')->where('operation_id', $id)->update(['input_ciphertext' => $encryption->encrypt(json_encode($input, JSON_THROW_ON_ERROR), false)]);
    (new RunOperation($id))->handle(app(OperationService::class));
    expect(Operation::query()->findOrFail($id)->status)->toBe(OperationStatus::Failed)
        ->and($this->primary->calls)->toHaveCount(0)->and($this->fallback->calls)->toHaveCount(0)
        ->and(app(QuotaService::class)->reservation($this->owner->id, $id)->state)->toBe(QuotaState::Released);
})->with([false, true]);
