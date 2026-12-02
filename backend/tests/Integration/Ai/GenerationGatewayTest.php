<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Accounting\RequestJournal;
use App\Modules\Ai\Application\Generation\FallbackPolicies;
use App\Modules\Ai\Application\Generation\GenerationGateway;
use App\Modules\Ai\Application\Generation\ModelAdapters;
use App\Modules\Ai\Application\Validation\ReferenceChecks;
use App\Modules\Auth\Domain\Models\User;
use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiGeneration;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiModelRefused;
use App\Shared\Contracts\Ai\AiModelReply;
use App\Shared\Contracts\Ai\AiModelReplyStatus;
use App\Shared\Contracts\Ai\AiResponseRejected;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\Operations\OperationContext;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\Http;
use Tests\Support\AiContractFixture as Fixture;
use Tests\Support\AiGatewayAdapter;
use Tests\Support\AiGatewayFixture as GatewayFixture;

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-01T12:00:00Z');
    $this->user = User::factory()->create();
    $operation = App\Shared\Infrastructure\Operations\Operation::query()->create(['user_id' => $this->user->id, 'type' => 'test.gateway-accounted', 'status' => App\Shared\Contracts\Operations\OperationStatus::Running, 'payload' => []]);
    $this->context = new OperationContext($operation->id, $this->user->id, []);
    $this->task = AiTaskType::SessionSummary;
    $this->input = Fixture::json(Fixture::input($this->task));
    GatewayFixture::register(GatewayFixture::manifest());
    config(['ai.routes.SESSION_SUMMARY' => GatewayFixture::policy()]);
    $this->clock = (object) ['seconds' => 0.0];
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => new AiModelReply(GatewayFixture::output()));
    $this->fallback = new AiGatewayAdapter('fixture-fallback', static fn() => new AiModelReply(GatewayFixture::output()));
    $this->gateway = function (?AiAnswerValidation $validation = null): GenerationGateway {
        return new GenerationGateway(
            app(FallbackPolicies::class),
            app(AiTaskRegistry::class),
            new ModelAdapters([$this->primary, $this->fallback]),
            app(AiJsonContracts::class),
            $validation ?? app(AiAnswerValidation::class),
            app(ReferenceChecks::class),
            app(RequestJournal::class),
            app(App\Modules\Ai\Application\Budgets\SpendingBudget::class),
            app(App\Modules\Ai\Application\Privacy\InputDisclosure::class),
            fn(): float => $this->clock->seconds,
        );
    };
    $this->generate = fn() => ($this->gateway)()->generate($this->task, $this->context, $this->input);
});

afterEach(function (): void {
    CarbonImmutable::setTestNow();
    // Release test-local closures and captured application graphs before the large corpus tests.
    unset($this->gateway, $this->generate, $this->primary, $this->fallback);
});

it('returns a checked primary answer without spending a fallback call', function (): void {
    $result = ($this->generate)();
    expect($result->usedFallback)->toBeFalse()->and($result->calls)->toBe(1)
        ->and($result->modelKey)->toBe('gateway-primary')->and($result->taskVersion)->toBe('primary/v1')
        ->and($result->answer->warnings)->toContain('legality_unconfirmed')
        ->and($this->primary->calls)->toHaveCount(1)->and($this->fallback->calls)->toBe([])
        ->and($this->primary->calls[0]->inputJson)->toBe(app(App\Modules\Ai\Application\Privacy\InputDisclosure::class)->prepare(json_decode($this->input, flags: JSON_THROW_ON_ERROR))->json)
        ->and($this->primary->calls[0]->configuration->maxOutputTokens)->toBe(1024);
    Http::assertNothingSent();
});

it('switches once on an expected failure and passes the same facts with the fallback configuration', function (): void {
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => throw new AiCallFailure());
    $result = ($this->generate)();
    expect($result->usedFallback)->toBeTrue()->and($result->calls)->toBe(2)
        ->and($result->modelKey)->toBe('gateway-fallback')->and($this->fallback->calls)->toHaveCount(1)
        ->and($this->fallback->calls[0]->inputJson)->toBe(app(App\Modules\Ai\Application\Privacy\InputDisclosure::class)->prepare(json_decode($this->input, flags: JSON_THROW_ON_ERROR))->json)
        ->and($this->fallback->calls[0]->configuration->maxOutputTokens)->toBe(512);
    $schema = json_decode($this->fallback->calls[0]->outputSchema, flags: JSON_THROW_ON_ERROR);
    expect($schema->properties->task_type->const)->toBe('SESSION_SUMMARY');
});

it('validates fallback replies as strictly as primary replies (AC-022)', function (string $bad): void {
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => throw new AiCallFailure());
    $this->fallback = new AiGatewayAdapter('fixture-fallback', static fn() => new AiModelReply($bad));
    expect(fn() => ($this->generate)())->toThrow(AiUnavailable::class);
    expect($this->primary->calls)->toHaveCount(1)->and($this->fallback->calls)->toHaveCount(1);
})->with(['broken JSON' => ['{'], 'undocumented task' => ['{"task_type":"FREE_CHAT"}']]);

it('recovers from malformed, truncated and factually inconsistent primary output', function (string $mode): void {
    $reply = GatewayFixture::output();
    if ($mode === 'bad-json') {
        $reply = '{';
    } elseif ($mode === 'inconsistent') {
        $data = json_decode($reply, true, flags: JSON_THROW_ON_ERROR);
        $data['data_quality'] = 'complete';
        $reply = Fixture::json($data);
    } elseif ($mode === 'unknown-source') {
        $data = json_decode($reply, true, flags: JSON_THROW_ON_ERROR);
        $data['recommendations'][0]['source_ids'] = ['invented'];
        $reply = Fixture::json($data);
    }
    $status = $mode === 'truncated' ? AiModelReplyStatus::Truncated : AiModelReplyStatus::Complete;
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => new AiModelReply($reply, $status));
    expect(($this->generate)()->usedFallback)->toBeTrue()->and($this->fallback->calls)->toHaveCount(1);
})->with(['bad-json', 'inconsistent', 'unknown-source', 'truncated']);

it('returns a safe final error after both transports fail without a third call', function (): void {
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => throw new AiCallFailure());
    $this->fallback = new AiGatewayAdapter('fixture-fallback', static fn() => throw new AiCallFailure());
    try {
        ($this->generate)();
        test()->fail('Expected a controlled failure.');
    } catch (AiUnavailable $error) {
        expect($error->status)->toBe(503)->and($error->errorCode)->toBe('ai_provider_unavailable')
            ->and($error->getMessage())->toBe('AI service is unavailable')->and($error->getPrevious())->toBeNull()
            ->and($error->extensions)->toBe([]);
    }
    expect($this->primary->calls)->toHaveCount(1)->and($this->fallback->calls)->toHaveCount(1);
});

it('does not route around a provider refusal or an unexpected programming error', function (bool $refusal): void {
    $this->primary = new AiGatewayAdapter('fixture-primary', static function () use ($refusal): AiModelReply {
        if (! $refusal) {
            throw new LogicException('Fixture programming error.');
        }
        return new AiModelReply('Do not disclose this provider response.', AiModelReplyStatus::Refused);
    });
    expect(fn() => ($this->generate)())->toThrow($refusal ? AiModelRefused::class : LogicException::class);
    expect($this->fallback->calls)->toBe([]);
})->with([true, false]);

it('checks access again before switching and never sends data after revocation', function (): void {
    $user = $this->user;
    $this->primary = new AiGatewayAdapter('fixture-primary', static function () use ($user): AiModelReply {
        $user->forceFill(['blocked_at' => now()])->save();
        throw new AiCallFailure();
    });
    expect(fn() => ($this->generate)())->toThrow(AiResponseRejected::class);
    expect($this->primary->calls)->toHaveCount(1)->and($this->fallback->calls)->toBe([]);
});

it('rejects invalid inputs and unavailable private policies before any call', function (string $mode): void {
    if ($mode === 'blocked') {
        $this->user->forceFill(['blocked_at' => now()])->save();
    } elseif ($mode === 'malformed') {
        $this->input = '{';
    } else {
        $input = Fixture::input($this->task);
        $input['photos'] = [['id' => Fixture::ID, 'media_type' => 'image/jpeg', 'sha256' => str_repeat('a', 64)]];
        $this->input = Fixture::json($input);
    }
    expect(fn() => ($this->generate)())->toThrow(AiResponseRejected::class);
    expect($this->primary->calls)->toBe([])->and($this->fallback->calls)->toBe([]);
})->with(['blocked', 'malformed', 'private-photo']);

it('uses remaining monotonic budget for fallback and rejects late successful replies', function (): void {
    config(['ai.routes.SESSION_SUMMARY.attempt_timeout_seconds' => 30]);
    $clock = $this->clock;
    $this->primary = new AiGatewayAdapter('fixture-primary', static function () use ($clock): AiModelReply {
        $clock->seconds += 25;
        throw new AiCallFailure();
    });
    $this->fallback = new AiGatewayAdapter('fixture-fallback', static function () use ($clock): AiModelReply {
        $clock->seconds += 10;
        return new AiModelReply(GatewayFixture::output());
    });
    expect(($this->generate)()->usedFallback)->toBeTrue()
        ->and($this->primary->calls[0]->timeoutSeconds)->toBe(30.0)
        ->and($this->fallback->calls[0]->timeoutSeconds)->toBe(15.0);
});

it('does not start fallback after the total deadline', function (bool $failure): void {
    $clock = $this->clock;
    $this->primary = new AiGatewayAdapter('fixture-primary', static function () use ($clock, $failure): AiModelReply {
        $clock->seconds = 40.0;
        if ($failure) {
            throw new AiCallFailure();
        }
        return new AiModelReply(GatewayFixture::output());
    });
    expect(fn() => ($this->generate)())->toThrow(AiUnavailable::class);
    expect($this->fallback->calls)->toBe([]);
})->with([true, false]);

it('discards an overlong primary attempt and tries fallback while total time remains', function (): void {
    $clock = $this->clock;
    $this->primary = new AiGatewayAdapter('fixture-primary', static function () use ($clock): AiModelReply {
        $clock->seconds = 15.0;
        return new AiModelReply(GatewayFixture::output());
    });
    expect(($this->generate)()->usedFallback)->toBeTrue()->and($this->fallback->calls)->toHaveCount(1);
});

it('provides stable opaque per-model keys without reusing the primary key for fallback', function (): void {
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => throw new AiCallFailure());
    ($this->generate)();
    $replay = ($this->generate)();
    $primary = $this->primary->calls[0]->idempotencyKey;
    $fallback = $this->fallback->calls[0]->idempotencyKey;
    expect($primary)->toMatch('/^[a-f0-9]{64}$/')->not->toBe($fallback)
        ->and($replay->replayed)->toBeTrue()
        ->and($this->primary->calls)->toHaveCount(1)
        ->and($this->fallback->calls)->toHaveCount(1);
});

it('handles absent adapters and an explicitly absent reserve without hidden retries', function (): void {
    $gateway = new GenerationGateway(
        app(FallbackPolicies::class),
        app(AiTaskRegistry::class),
        new ModelAdapters([]),
        app(AiJsonContracts::class),
        app(AiAnswerValidation::class),
        app(ReferenceChecks::class),
        app(RequestJournal::class),
        app(App\Modules\Ai\Application\Budgets\SpendingBudget::class),
        app(App\Modules\Ai\Application\Privacy\InputDisclosure::class),
    );
    expect(fn() => $gateway->generate($this->task, $this->context, $this->input))->toThrow(AiUnavailable::class);
    $operation = App\Shared\Infrastructure\Operations\Operation::query()->create(['user_id' => $this->user->id, 'type' => 'test.gateway-second', 'status' => App\Shared\Contracts\Operations\OperationStatus::Running, 'payload' => []]);
    $this->context = new OperationContext($operation->id, $this->user->id, []);
    config(['ai.routes.SESSION_SUMMARY.fallback_version' => null]);
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => throw new AiCallFailure());
    expect(fn() => ($this->generate)())->toThrow(AiUnavailable::class);
    expect($this->primary->calls)->toHaveCount(1)->and($this->fallback->calls)->toBe([]);
});

it('does not activate unconfigured tasks and rejects malformed server policies before calling models', function (Closure $change): void {
    $policy = GatewayFixture::policy();
    $change($policy);
    config(['ai.routes.SESSION_SUMMARY' => $policy]);
    expect(fn() => ($this->generate)())->toThrow(AiUnavailable::class);
    expect($this->primary->calls)->toBe([])->and($this->fallback->calls)->toBe([]);
})->with([
    'empty route' => [function (array &$p): void {
        $p = [];
    }],
    'missing field' => [function (array &$p): void {
        unset($p['fallback_version']);
    }],
    'unknown field' => [function (array &$p): void {
        $p['api_key'] = 'never-log';
    }],
    'same versions' => [function (array &$p): void {
        $p['fallback_version'] = $p['primary_version'];
    }],
    'unknown revision' => [function (array &$p): void {
        $p['fallback_version'] = 'missing';
    }],
    'string duration' => [function (array &$p): void {
        $p['attempt_timeout_seconds'] = '15';
    }],
    'zero duration' => [function (array &$p): void {
        $p['attempt_timeout_seconds'] = 0;
    }],
    'timeout above worker headroom' => [function (array &$p): void {
        $p['total_timeout_seconds'] = 60;
    }],
    'attempt above total' => [function (array &$p): void {
        $p['attempt_timeout_seconds'] = 41;
    }],
]);

it('requires distinct models and identical input/output contracts for an explicit reserve', function (string $mode): void {
    $manifest = GatewayFixture::manifest();
    $manifest['tasks'][1]['version'] = 'another/v1';
    if ($mode === 'same-model') {
        $manifest['tasks'][1]['model_key'] = 'gateway-primary';
    } else {
        $manifest['tasks'][1]['output_contract_version'] = 'ai-output/v1';
    }
    GatewayFixture::register($manifest);
    config(['ai.routes.SESSION_SUMMARY.fallback_version' => 'another/v1']);
    expect(fn() => ($this->generate)())->toThrow(AiUnavailable::class);
    expect($this->primary->calls)->toBe([])->and($this->fallback->calls)->toBe([]);
})->with(['same-model', 'different-contract']);

it('does not accept duplicate adapters or confuse their provider identities', function (): void {
    expect(fn() => new ModelAdapters([$this->primary, $this->primary]))->toThrow(LogicException::class);
    expect((new ModelAdapters([$this->primary]))->for('fixture-fallback'))->toBeNull();
});

it('works through container registration with no implicit task activation', function (): void {
    config(['ai.routes' => []]);
    expect(fn() => app(AiGeneration::class)->generate($this->task, $this->context, $this->input))->toThrow(AiUnavailable::class);
});

it('switches and validates the exact task across the whole V1 catalogue', function (AiTaskType $task): void {
    GatewayFixture::register(GatewayFixture::manifest($task));
    config(['ai.routes.' . $task->value => GatewayFixture::policy()]);
    $this->task = $task;
    $input = Fixture::input($task);
    if ($task === AiTaskType::DailyRecommendation) {
        app(App\Modules\Waterbody\Application\WaterbodyImporter::class)->import([json_encode(['type' => 'Feature',
            'geometry' => ['type' => 'Polygon', 'coordinates' => [[[24, 61], [24.01, 61], [24.01, 61.01], [24, 61.01], [24, 61]]]],
            'properties' => ['source' => 'hydrolakes-v10', 'source_id' => 'gateway-task', 'kind' => 'lake', 'country_code' => 'FI', 'area_m2' => 150000]], JSON_THROW_ON_ERROR)]);
        $input['facts']['waterbody_id'] = App\Modules\Waterbody\Domain\WaterbodyId::for('hydrolakes-v10', 'gateway-task');
    }
    $this->input = Fixture::json($input);
    $this->primary = new AiGatewayAdapter('fixture-primary', static fn() => throw new AiCallFailure());
    $this->fallback = new AiGatewayAdapter('fixture-fallback', static fn() => new AiModelReply(GatewayFixture::output($task)));
    $result = ($this->generate)();
    expect($result->usedFallback)->toBeTrue()
        ->and(json_decode($result->answer->json(), true, flags: JSON_THROW_ON_ERROR)['task_type'])->toBe($task->value);
})->with(AiTaskType::cases());

it('allows distinct models from one explicitly configured provider', function (): void {
    $manifest = GatewayFixture::manifest();
    $manifest['models'] = [['key' => 'same-provider-reserve', 'provider' => 'fixture-primary', 'remote_model' => 'another-snapshot', 'accepts_images' => true, 'max_output_tokens' => 4096]];
    $manifest['tasks'] = [[...$manifest['tasks'][1], 'version' => 'same-provider/v1', 'model_key' => 'same-provider-reserve']];
    GatewayFixture::register($manifest);
    config(['ai.routes.SESSION_SUMMARY.fallback_version' => 'same-provider/v1']);
    $this->primary = new AiGatewayAdapter('fixture-primary', static function ($call): AiModelReply {
        if ($call->configuration->remoteModel === 'primary-snapshot') {
            throw new AiCallFailure();
        }
        return new AiModelReply(GatewayFixture::output());
    });
    expect(($this->generate)()->usedFallback)->toBeTrue()
        ->and($this->primary->calls)->toHaveCount(2)->and($this->fallback->calls)->toBe([]);
});

it('does not publish a checked answer when validation consumed the remaining deadline', function (): void {
    $clock = $this->clock;
    $real = app(AiAnswerValidation::class);
    $validation = new class ($real, $clock) implements AiAnswerValidation {
        public function __construct(private AiAnswerValidation $real, private stdClass $clock) {}
        public function validate(App\Shared\Contracts\Ai\AiTaskConfiguration $configuration, OperationContext $context, string $inputJson, string $outputJson, array $zoneIds = []): App\Shared\Contracts\Ai\CheckedAiAnswer
        {
            $result = $this->real->validate($configuration, $context, $inputJson, $outputJson, $zoneIds);
            $this->clock->seconds = 40.0;
            return $result;
        }
    };
    $gateway = ($this->gateway)($validation);
    expect(fn() => $gateway->generate($this->task, $this->context, $this->input))->toThrow(AiUnavailable::class);
    expect($this->fallback->calls)->toBe([]);
});

it('does not send a paid call if reserving money exhausts the shared deadline', function (): void {
    $gateway = new GenerationGateway(
        app(FallbackPolicies::class),
        app(AiTaskRegistry::class),
        new ModelAdapters([$this->primary, $this->fallback]),
        app(AiJsonContracts::class),
        app(AiAnswerValidation::class),
        app(ReferenceChecks::class),
        app(RequestJournal::class),
        app(App\Modules\Ai\Application\Budgets\SpendingBudget::class),
        app(App\Modules\Ai\Application\Privacy\InputDisclosure::class),
        static fn(): float => Illuminate\Support\Facades\DB::table('ai_budget_reservations')->exists() ? 40.0 : 0.0,
    );
    expect(fn() => $gateway->generate($this->task, $this->context, $this->input))->toThrow(AiUnavailable::class);
    expect($this->primary->calls)->toBe([])->and($this->fallback->calls)->toBe([])
        ->and(Illuminate\Support\Facades\DB::table('ai_provider_calls')->count())->toBe(0);
});

it('reduces transport timeout by time already spent reserving money', function (): void {
    $gateway = new GenerationGateway(
        app(FallbackPolicies::class),
        app(AiTaskRegistry::class),
        new ModelAdapters([$this->primary, $this->fallback]),
        app(AiJsonContracts::class),
        app(AiAnswerValidation::class),
        app(ReferenceChecks::class),
        app(RequestJournal::class),
        app(App\Modules\Ai\Application\Budgets\SpendingBudget::class),
        app(App\Modules\Ai\Application\Privacy\InputDisclosure::class),
        static fn(): float => Illuminate\Support\Facades\DB::table('ai_budget_reservations')->exists() ? 30.0 : 0.0,
    );
    $gateway->generate($this->task, $this->context, $this->input);
    expect($this->primary->calls[0]->timeoutSeconds)->toBe(10.0)->and($this->fallback->calls)->toBe([]);
});
