<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Validation\AnswerValidator;
use App\Modules\Ai\Application\Validation\FactClaims;
use App\Modules\Ai\Application\Validation\ReferenceChecks;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiRegulationDecision;
use App\Shared\Contracts\Ai\AiRegulationVerifier;
use App\Shared\Contracts\Ai\AiResponseRejected;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Operations\OperationContext;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Tests\Support\AiContractFixture as Fixture;

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-01T12:00:00Z');
    $this->user = User::factory()->create();
    app(WaterbodyImporter::class)->import([json_encode(['type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[24, 61], [24.01, 61], [24.01, 61.01], [24, 61.01], [24, 61]]]],
        'properties' => ['source' => 'hydrolakes-v10', 'source_id' => 'ai-answer', 'kind' => 'lake', 'country_code' => 'FI', 'area_m2' => 150000]], JSON_THROW_ON_ERROR)]);
    $this->context = new OperationContext((string) Str::uuid(), $this->user->id, []);
    $this->input = Fixture::input();
    $this->input['facts']['waterbody_id'] = WaterbodyId::for('hydrolakes-v10', 'ai-answer');
    $this->input['facts']['sections']['weather'] = [
        'status' => 'available', 'data' => (object) ['air_temperature_k' => 275.15],
        'sources' => [['id' => 'fixture-weather', 'expires_at' => '2026-12-01T13:00:00Z']],
        'reason' => null, 'expires_at' => '2026-12-01T13:00:00Z', 'stale' => false,
    ];
    $this->output = Fixture::output();
    $this->output['schema_version'] = 'ai-output/v2';
    $this->output['valid_until'] = '2026-12-01T12:30:00Z';
    $this->output['fact_claims'] = [['id' => 'air-temperature', 'section' => 'weather', 'path' => '/air_temperature_k', 'value' => 275.15, 'source_ids' => ['fixture-weather']]];
    $this->output['recommendations'][0]['fact_claim_ids'] = ['air-temperature'];
    $this->output['recommendations'][0]['source_ids'] = ['fixture-weather'];
    $this->configuration = Fixture::configuration(output: 'ai-output/v2');
    $this->validate = fn() => app(AiAnswerValidation::class)->validate($this->configuration, $this->context, Fixture::json($this->input), Fixture::json($this->output));
});

afterEach(function (): void {
    CarbonImmutable::setTestNow();
});

it('checks grounded facts for all ten tasks and preserves free interpretation and model confidence', function (AiTaskType $task): void {
    $this->configuration = Fixture::configuration($task, output: 'ai-output/v2');
    $this->input['task_type'] = $task->value;
    $this->output['task_type'] = $task->value;
    $this->output['recommendations'][0]['reason'] = 'Try a slower presentation; success is uncertain.';
    $this->output['recommendations'][0]['confidence'] = 0.65;
    $checked = ($this->validate)();
    $output = json_decode($checked->json(), true, flags: JSON_THROW_ON_ERROR);
    expect($output['recommendations'][0]['reason'])->toBe('Try a slower presentation; success is uncertain.')
        ->and($output['recommendations'][0]['confidence'])->toBe(0.65)
        ->and($checked->regulations)->toBe(AiRegulationDecision::Unknown)
        ->and($checked->warnings)->toContain('legality_unconfirmed', 'ai_interpretation_not_guaranteed')
        ->and($checked->inputSha256)->toBe(hash('sha256', Fixture::json($this->input)));
    Http::assertNothingSent();
})->with(AiTaskType::cases());

it('rejects incorrect declared facts and broken claim links', function (Closure $change): void {
    $change($this);
    expect(fn() => ($this->validate)())->toThrow(AiResponseRejected::class);
})->with([
    'changed temperature' => [function ($t): void {
        $t->output['fact_claims'][0]['value'] = 280.15;
    }],
    'string is not a numeric fact' => [function ($t): void {
        $t->output['fact_claims'][0]['value'] = '275.15';
    }],
    'invented pointer' => [function ($t): void {
        $t->output['fact_claims'][0]['path'] = '/water_depth_m';
    }],
    'missing fact section' => [function ($t): void {
        $t->output['fact_claims'][0]['section'] = 'population';
    }],
    'unknown claim source' => [function ($t): void {
        $t->output['fact_claims'][0]['source_ids'] = ['invented'];
    }],
    'claim source omitted from recommendation' => [function ($t): void {
        $t->output['recommendations'][0]['source_ids'] = [];
    }],
    'unreferenced claim' => [function ($t): void {
        $t->output['recommendations'][0]['fact_claim_ids'] = [];
    }],
    'unknown claim id' => [function ($t): void {
        $t->output['recommendations'][0]['fact_claim_ids'] = ['invented'];
    }],
    'duplicate claim' => [function ($t): void {
        $t->output['fact_claims'][] = $t->output['fact_claims'][0];
    }],
    'invalid pointer escape' => [function ($t): void {
        $t->output['fact_claims'][0]['path'] = '/~2invalid';
    }],
    'unavailable with recommendations' => [function ($t): void {
        $t->output['status'] = 'unavailable';
    }],
    'complete despite known gaps' => [function ($t): void {
        $t->output['data_quality'] = 'complete';
    }],
    'ok despite known gaps' => [function ($t): void {
        $t->output['status'] = 'ok';
    }],
    'malformed response version' => [function ($t): void {
        $t->output['schema_version'] = 'ai-output/v1';
    }],
]);

it('handles escaped JSON pointers, array indexes, null and object-key order without coercion', function (): void {
    $this->input['facts']['sections']['weather']['data'] = (object) ['a/b' => (object) ['~name' => [null, false, (object) ['b' => 2, 'a' => 1]]]];
    $this->output['fact_claims'][0]['path'] = '/a~1b/~0name/0';
    $this->output['fact_claims'][0]['value'] = null;
    expect(($this->validate)()->json())->toBeString();
    $this->output['fact_claims'][0]['path'] = '/a~1b/~0name/2';
    $this->output['fact_claims'][0]['value'] = (object) ['a' => 1, 'b' => 2];
    expect(($this->validate)()->json())->toBeString();
    $this->output['fact_claims'][0]['path'] = '/a~1b/~0name/02';
    expect(fn() => ($this->validate)())->toThrow(AiResponseRejected::class);
});

it('retains uncertainty when expiry is unknown and rechecks time after model latency', function (): void {
    $this->input['facts']['sections']['weather']['expires_at'] = null;
    $this->output['valid_until'] = null;
    expect(($this->validate)()->warnings)->toContain('validity_unknown');
    CarbonImmutable::setTestNow('2026-12-01T13:00:00Z');
    expect(fn() => ($this->validate)())->toThrow(AiResponseRejected::class);
});

it('does not allow an unknown rules source to become confirmed legal permission', function (): void {
    $this->input['facts']['sections']['regulations'] = [
        'status' => 'available', 'data' => (object) ['allowed' => true],
        'sources' => [['id' => 'fixture-weather']], 'reason' => null, 'expires_at' => '2026-12-01T13:00:00Z', 'stale' => false,
    ];
    $this->input['facts']['gaps'] = [];
    $this->output['fact_claims'][0]['section'] = 'regulations';
    $this->output['fact_claims'][0]['path'] = '/allowed';
    $this->output['fact_claims'][0]['value'] = true;
    expect(fn() => ($this->validate)())->toThrow(AiResponseRejected::class);
});

it('uses the server rules decision and blocks advice for a prohibited requested action', function (): void {
    $rules = new class implements AiRegulationVerifier {
        public function decision(OperationContext $context, string $inputJson, DateTimeImmutable $at): AiRegulationDecision
        {
            return AiRegulationDecision::Prohibited;
        }
    };
    $validator = new AnswerValidator(app(AiJsonContracts::class), app(ReferenceChecks::class), new FactClaims(), $rules);
    expect(fn() => $validator->validate($this->configuration, $this->context, Fixture::json($this->input), Fixture::json($this->output)))->toThrow(AiResponseRejected::class);
    $this->output['recommendations'] = [];
    $this->output['fact_claims'] = [];
    $this->output['status'] = 'unavailable';
    expect($validator->validate($this->configuration, $this->context, Fixture::json($this->input), Fixture::json($this->output))->regulations)->toBe(AiRegulationDecision::Prohibited);
});

it('does not treat the retained v1 structural contract as the v2 factual gate', function (): void {
    expect(fn() => app(AiAnswerValidation::class)->validate(Fixture::configuration(), $this->context, Fixture::json($this->input), Fixture::json(Fixture::output())))->toThrow(AiResponseRejected::class);
});
