<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Validation\FactSnapshot;
use App\Modules\Ai\Application\Validation\ObjectAccess;
use App\Modules\Ai\Application\Validation\ReferenceChecks;
use App\Modules\Auth\Application\Ai\AccountObjectVerifier;
use App\Modules\Auth\Domain\Models\User;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiObjectKind;
use App\Shared\Contracts\Ai\AiResponseRejected;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Operations\OperationContext;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\Support\AiContractFixture as Fixture;
use Tests\Support\AiPrivateObjectFixture;

beforeEach(function (): void {
    $this->user = User::factory()->create();
    $this->context = new OperationContext((string) Str::uuid(), $this->user->id, []);
    $this->configuration = Fixture::configuration(AiTaskType::SessionSummary);
    $this->input = Fixture::input(AiTaskType::SessionSummary);
    $this->input['facts']['sections']['weather'] = [
        'status' => 'available', 'data' => (object) ['air_temperature_k' => 275.15],
        'sources' => [['id' => 'fixture-weather', 'expires_at' => '2026-12-01T13:00:00Z']],
        'reason' => null, 'expires_at' => '2026-12-01T13:00:00Z', 'stale' => false,
    ];
    $this->output = Fixture::output(AiTaskType::SessionSummary);
    $this->output['recommendations'][0]['source_ids'] = ['fixture-weather'];
    $this->output['valid_until'] = '2026-12-01T12:30:00Z';
    $this->now = new DateTimeImmutable('2026-12-01T12:00:00Z');
    DB::statement('CREATE TABLE ai_test_objects (id uuid, kind text, owner_id uuid, waterbody_id uuid, sha256 text, deleted_at timestamptz, PRIMARY KEY (id, kind))');
    $this->checks = new ReferenceChecks(new ObjectAccess([
        new AccountObjectVerifier(),
        new AiPrivateObjectFixture(AiObjectKind::Tackle), new AiPrivateObjectFixture(AiObjectKind::Photo),
        new AiPrivateObjectFixture(AiObjectKind::Session), new AiPrivateObjectFixture(AiObjectKind::Zone),
    ]));
    $this->check = function (array $zoneIds = []): void {
        $contracts = app(AiJsonContracts::class);
        $input = $contracts->input($this->configuration, Fixture::json($this->input));
        $output = $contracts->output($this->configuration, Fixture::json($this->output));
        $this->checks->check($this->context, $input, $output, new FactSnapshot($input->facts, $this->now), $this->now, $zoneIds);
    };
});

it('accepts existing owner-scoped references and rechecks deletion and access after model latency', function (): void {
    DB::table('ai_test_objects')->insert(['id' => Fixture::ID, 'owner_id' => $this->user->id, 'kind' => 'tackle']);
    $this->input['tackle'] = [['id' => Fixture::ID, 'data' => new stdClass(), 'source_ids' => ['fixture-weather']]];
    $this->output['recommendations'][0]['tackle_ids'] = [strtoupper(Fixture::ID)];
    ($this->check)();
    DB::table('ai_test_objects')->where('id', Fixture::ID)->update(['deleted_at' => now()]);
    expect(fn() => ($this->check)())->toThrow(AiResponseRejected::class);
});

it('rejects another owners private objects even when their ids are present in the input', function (): void {
    DB::table('ai_test_objects')->insert(['id' => Fixture::ID, 'owner_id' => User::factory()->create()->id, 'kind' => 'tackle']);
    $this->input['tackle'] = [['id' => Fixture::ID, 'data' => new stdClass(), 'source_ids' => []]];
    expect(fn() => ($this->check)())->toThrow(AiResponseRejected::class);
});

it('rejects an output object that exists but was not supplied to the model', function (): void {
    DB::table('ai_test_objects')->insert(['id' => Fixture::ID, 'owner_id' => $this->user->id, 'kind' => 'tackle']);
    $this->output['recommendations'][0]['tackle_ids'] = [Fixture::ID];
    expect(fn() => ($this->check)())->toThrow(AiResponseRejected::class);
});

it('checks photo content digests against current owner storage', function (): void {
    DB::table('ai_test_objects')->insert(['id' => Fixture::ID, 'owner_id' => $this->user->id, 'kind' => 'photo', 'sha256' => str_repeat('a', 64)]);
    $this->input['photos'] = [['id' => Fixture::ID, 'media_type' => 'image/jpeg', 'sha256' => str_repeat('a', 64)]];
    ($this->check)();
    DB::table('ai_test_objects')->where('id', Fixture::ID)->update(['sha256' => str_repeat('b', 64)]);
    expect(fn() => ($this->check)())->toThrow(AiResponseRejected::class);
});

it('requires trusted zone scope and the owning modules current check', function (): void {
    DB::table('ai_test_objects')->insert(['id' => Fixture::ID, 'owner_id' => $this->user->id, 'kind' => 'zone']);
    $this->output['recommendations'][0]['zone_ids'] = [Fixture::ID];
    expect(fn() => ($this->check)())->toThrow(AiResponseRejected::class);
    ($this->check)([Fixture::ID]);
    DB::table('ai_test_objects')->where('id', Fixture::ID)->update(['owner_id' => User::factory()->create()->id]);
    expect(fn() => ($this->check)([Fixture::ID]))->toThrow(AiResponseRejected::class);
});

it('rejects source, expiry, duplication and missing-data inconsistencies', function (Closure $change): void {
    $change($this);
    expect(fn() => ($this->check)())->toThrow(AiResponseRejected::class);
})->with([
    'unknown citation' => [function ($t): void {
        $t->output['recommendations'][0]['source_ids'] = ['invented'];
    }],
    'unknown context source' => [function ($t): void {
        $t->input['constraints'] = [['id' => 'x', 'data' => new stdClass(), 'source_ids' => ['invented']]];
    }],
    'omitted unknown rules' => [function ($t): void {
        $t->output['missing_data'] = [];
    }],
    'expired response' => [function ($t): void {
        $t->output['valid_until'] = '2026-12-01T12:00:00Z';
    }],
    'response beyond source expiry' => [function ($t): void {
        $t->output['valid_until'] = '2026-12-01T13:00:01Z';
    }],
    'expired cited source' => [function ($t): void {
        $t->input['facts']['sections']['weather']['sources'][0]['expires_at'] = '2026-12-01T12:00:00Z';
    }],
    'unknown source validity' => [function ($t): void {
        $t->input['facts']['sections']['weather']['sources'][0]['expires_at'] = null;
    }],
    'duplicate recommendation ids' => [function ($t): void {
        $t->output['recommendations'][] = $t->output['recommendations'][0];
    }],
    'blocked actor' => [function ($t): void {
        $t->user->forceFill(['blocked_at' => now()])->save();
    }],
    'future source update' => [function ($t): void {
        $t->input['facts']['sections']['weather']['sources'][0]['updated_at'] = '2026-12-01T12:00:01Z';
    }],
]);

it('does not invent an expiry when source validity is unknown', function (): void {
    $this->input['facts']['sections']['weather']['sources'][0]['expires_at'] = null;
    $this->output['valid_until'] = null;
    expect(fn() => ($this->check)())->not->toThrow(AiResponseRejected::class);
});

it('does not let a second fresh occurrence of a source hide its expired evidence', function (): void {
    $this->input['facts']['sections']['weather']['sources'][0]['expires_at'] = '2026-12-01T12:00:00Z';
    $this->input['facts']['sections']['another'] = $this->input['facts']['sections']['weather'];
    $this->input['facts']['sections']['another']['sources'][0]['expires_at'] = '2026-12-01T13:00:00Z';
    expect(fn() => ($this->check)())->toThrow(AiResponseRejected::class);
});
