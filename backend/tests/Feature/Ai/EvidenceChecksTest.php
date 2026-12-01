<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Validation\FactSnapshot;
use App\Modules\Ai\Application\Validation\ObjectAccess;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiObjectKind;
use App\Shared\Contracts\Ai\AiObjectVerifier;
use App\Shared\Contracts\Ai\AiResponseRejected;
use Illuminate\Support\Facades\DB;
use Tests\Support\AiContractFixture as Fixture;

function aiEvidenceSnapshot(array $input, string $now = '2026-12-01T12:00:00Z'): FactSnapshot
{
    $parsed = app(AiJsonContracts::class)->input(Fixture::configuration(), Fixture::json($input));
    return new FactSnapshot($parsed->facts, new DateTimeImmutable($now));
}

it('verifies an active account using current database state and normalises UUID casing', function (): void {
    $user = User::factory()->create();
    $access = app(ObjectAccess::class);
    $access->check(strtoupper($user->id), AiObjectKind::Account, $user->id);
    $user->forceFill(['blocked_at' => now()])->save();
    expect(fn() => $access->check($user->id, AiObjectKind::Account, $user->id))->toThrow(AiResponseRejected::class);
});

it('rejects deleted, unverified and pending-deletion accounts and different account ids', function (string $condition): void {
    $user = User::factory()->create();
    $id = $user->id;
    if ($condition === 'deleted') {
        $user->delete();
    } elseif ($condition === 'other') {
        $id = User::factory()->create()->id;
    } else {
        $user->forceFill(match ($condition) {
            'unverified' => ['email_verified_at' => null],
            'deletion_requested' => ['deletion_requested_at' => now()],
            default => ['deletion_scheduled_for' => now()->addDay()],
        })->save();
    }
    expect(fn() => app(ObjectAccess::class)->check($user->id, AiObjectKind::Account, $id))->toThrow(AiResponseRejected::class);
})->with(['deleted', 'other', 'unverified', 'deletion_requested', 'deletion_scheduled']);

it('checks real catalogue existence and scope without accepting a private zone as a public waterbody', function (): void {
    $user = User::factory()->create();
    app(WaterbodyImporter::class)->import([json_encode(['type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[24, 61], [24.01, 61], [24.01, 61.01], [24, 61.01], [24, 61]]]],
        'properties' => ['source' => 'hydrolakes-v10', 'source_id' => 'ai-validation', 'kind' => 'lake', 'country_code' => 'FI', 'area_m2' => 150000]], JSON_THROW_ON_ERROR)]);
    $id = WaterbodyId::for('hydrolakes-v10', 'ai-validation');
    $access = app(ObjectAccess::class);
    $access->check($user->id, AiObjectKind::Waterbody, $id, $id);
    expect(fn() => $access->check($user->id, AiObjectKind::Waterbody, $id, Fixture::ID))->toThrow(AiResponseRejected::class);
    expect(fn() => $access->check($user->id, AiObjectKind::Zone, $id, $id))->toThrow(AiResponseRejected::class);
    DB::table('waterbodies')->where('id', $id)->delete();
    expect(fn() => $access->check($user->id, AiObjectKind::Waterbody, $id))->toThrow(AiResponseRejected::class);
});

it('denies missing private-object verifiers and malformed identifiers', function (AiObjectKind $kind): void {
    expect(fn() => app(ObjectAccess::class)->check(Fixture::ID, $kind, Fixture::ID))->toThrow(AiResponseRejected::class);
    expect(fn() => app(ObjectAccess::class)->check('invalid', $kind, 'invalid'))->toThrow(AiResponseRejected::class);
})->with([AiObjectKind::Tackle, AiObjectKind::Zone, AiObjectKind::Session, AiObjectKind::Photo]);

it('refuses duplicate verifier registrations', function (): void {
    $verifier = new class implements AiObjectVerifier {
        public function kind(): AiObjectKind
        {
            return AiObjectKind::Photo;
        }
        public function allows(string $ownerId, string $id, ?string $waterbodyId, ?string $sha256): bool
        {
            return false;
        }
    };
    expect(fn() => new ObjectAccess([$verifier, $verifier]))->toThrow(LogicException::class);
});

it('preserves unknown facts and validates the daily period by instant rather than object identity', function (): void {
    $input = Fixture::input();
    $input['facts']['period'] = ['start' => '2026-12-02T00:00:00+02:00', 'end_exclusive' => '2026-12-03T00:00:00+02:00'];
    $snapshot = aiEvidenceSnapshot($input);
    expect($snapshot->gaps)->toBe(['regulations'])->and($snapshot->sourceIds([]))->toBe([])->and($snapshot->expiry([], new DateTimeImmutable('2026-12-01T12:00:00Z')))->toBeNull();
});

it('rejects inconsistent fact provenance and calendar context', function (Closure $change): void {
    $input = Fixture::input();
    $change($input);
    expect(fn() => aiEvidenceSnapshot($input))->toThrow(AiResponseRejected::class);
})->with([
    'future snapshot' => [function (array &$i): void {
        $i['facts']['collected_at'] = '2026-12-01T12:00:01Z';
    }],
    'omitted gap' => [function (array &$i): void {
        $i['facts']['gaps'] = [];
    }],
    'invented gap' => [function (array &$i): void {
        $i['facts']['gaps'][] = 'invented';
    }],
    'wrong local period' => [function (array &$i): void {
        $i['facts']['period']['end_exclusive'] = '2026-12-03T22:00:00Z';
    }],
    'unknown timezone' => [function (array &$i): void {
        $i['facts']['timezone'] = 'Unknown/Zone';
    }],
]);

it('checks source and section expiry at validation time without inventing a TTL', function (): void {
    $input = Fixture::input();
    $input['facts']['sections']['weather'] = [
        'status' => 'available', 'data' => (object) ['air_temperature_k' => 275.15],
        'sources' => [['id' => 'fixture-weather', 'updated_at' => '2026-12-01T11:00:00Z', 'expires_at' => '2026-12-01T13:00:00Z']],
        'reason' => null, 'expires_at' => '2026-12-01T13:00:00Z', 'stale' => false,
    ];
    $snapshot = aiEvidenceSnapshot($input);
    $now = new DateTimeImmutable('2026-12-01T12:00:00Z');
    expect($snapshot->sourceIds(['weather']))->toBe(['fixture-weather'])
        ->and($snapshot->expiry(['weather'], $now)?->format(DATE_ATOM))->toBe('2026-12-01T13:00:00+00:00');
    expect(fn() => $snapshot->expiry(['weather'], new DateTimeImmutable('2026-12-01T13:00:00Z')))->toThrow(AiResponseRejected::class);
    expect($snapshot->missingAt(new DateTimeImmutable('2026-12-01T13:00:00Z')))->toBe(['regulations', 'weather']);
    $input['facts']['sections']['weather']['expires_at'] = null;
    expect(aiEvidenceSnapshot($input)->expiry(['weather'], $now))->toBeNull();
    expect(fn() => $snapshot->sourceIds(['missing']))->toThrow(AiResponseRejected::class);
    expect(fn() => $snapshot->expiry(['regulations'], $now))->toThrow(AiResponseRejected::class);
});
