<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\FishingSessions\Application\FishingHistory;
use App\Modules\FishingSessions\Application\Pressure\PressureObservations;
use App\Modules\FishingSessions\Application\Pressure\PressureProjection;
use App\Modules\FishingSessions\Application\Sync\PressureConsentSyncEntity;
use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncStatus;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;

function pressureConsent(string $owner, bool $enabled, ?int $base): App\Shared\Contracts\Sync\SyncResult
{
    return app(PressureConsentSyncEntity::class)->apply($owner, new SyncOperation((string) Str::uuid(), 'fishing_pressure_consent', $owner, SyncAction::Upsert, $base, ['enabled' => $enabled]));
}

/** @return array{string,string,array<string,mixed>} */
function pressureHistory(string $owner): array
{
    $wire = json_decode(file_get_contents(base_path('tests/Fixtures/fishing-sync-v1.json')), true, flags: JSON_THROW_ON_ERROR);
    $id = (string) Str::uuid();
    $event = (string) Str::uuid();
    $wire['session']['session']['id'] = $id;
    $wire['session']['session']['owner_id'] = $owner;
    $wire['session']['session']['input']['waterbody_id'] = (string) Str::uuid();
    $wire['session']['session']['input']['place_name'] = 'PRIVATE_PRESSURE_CANARY';
    $wire['event']['event']['id'] = $event;
    $wire['event']['event']['owner_id'] = $owner;
    $wire['event']['event']['session_id'] = $id;
    $wire['event']['catch_details']['event_id'] = $event;
    $wire['event']['catch_details']['owner_id'] = $owner;
    $wire['event']['catch_details']['session_id'] = $id;
    $wire['event']['catch_details']['input']['quantity'] = 2;
    $wire['event']['catch_details']['input']['outcomes'] = ['retained' => 1, 'released' => 1, 'unknown' => 0];
    $history = app(FishingHistory::class);
    expect($history->apply($owner, 'fishing_session', $id, null, $wire['session'])->status)->toBe(SyncStatus::Applied);
    expect($history->apply($owner, 'fishing_event', $event, null, $wire['event'])->status)->toBe(SyncStatus::Applied);
    return [$id, $event, $wire];
}

function pressureData(string $session): array
{
    $ciphertext = DB::table('fishing_pressure_observations')->where('session_id', $session)->value('payload_ciphertext');
    return json_decode(app('encrypter')->decrypt($ciphertext, false), true, flags: JSON_THROW_ON_ERROR);
}

beforeEach(function (): void {
    Http::preventStrayRequests();
    $this->owner = User::factory()->create()->id;
});

it('defaults to no participation and exposes only the owners consent through sync', function (): void {
    [$id] = pressureHistory($this->owner);
    expect(DB::table('fishing_pressure_observations')->count())->toBe(0);
    $entity = app(PressureConsentSyncEntity::class);
    $changes = $entity->changes($this->owner, 0, 100);
    expect($changes)->toHaveCount(1)->and($changes[0]->data)->toBe(['enabled' => false]);
    $other = User::factory()->create()->id;
    $foreign = $entity->apply($other, new SyncOperation((string) Str::uuid(), $entity->name(), $this->owner, SyncAction::Upsert, 1, ['enabled' => true]));
    expect($foreign->code)->toBe('not_found')->and($entity->changes($other, 0, 100)[0]->id)->toBe($other);
    expect(pressureConsent($this->owner, true, null)->status)->toBe(SyncStatus::Conflict);
    expect(pressureConsent($this->owner, true, 1)->status)->toBe(SyncStatus::Applied);
    $data = pressureData($id);
    expect($data['effort_seconds'])->toBeNull()->and($data['catch_completeness'])->toBe('unknown')
        ->and($data['verified_zero_catch'])->toBeFalse()->and($data['catches'][0]['outcomes'])->toBe(['retained' => 1, 'released' => 1, 'unknown' => 0]);
    expect(json_encode($data))->not->toContain('PRIVATE_PRESSURE_CANARY', 'notes', 'photo_ids', 'latitude', 'longitude');
    Http::assertNothingSent();
});

it('replaces edits idempotently and rebuilds the same projection after late sync', function (): void {
    [$id, $event, $wire] = pressureHistory($this->owner);
    app(PressureConsentSyncEntity::class)->changes($this->owner, 0, 100);
    pressureConsent($this->owner, true, 1);
    $before = DB::table('fishing_pressure_observations')->where('session_id', $id)->first();
    app(PressureObservations::class)->rebuild($this->owner);
    expect(DB::table('fishing_pressure_observations')->where('session_id', $id)->value('sync_seq'))->toBe($before->sync_seq);
    $wire['event']['catch_details']['input']['quantity'] = 3;
    $wire['event']['catch_details']['input']['outcomes'] = null;
    $history = app(FishingHistory::class);
    expect($history->apply($this->owner, 'fishing_event', $event, 1, $wire['event'])->status)->toBe(SyncStatus::Applied);
    $data = pressureData($id);
    expect($data['catches'])->toHaveCount(1)->and($data['catches'][0]['outcomes'])->toBe(['retained' => 0, 'released' => 0, 'unknown' => 3]);
    $seq = DB::table('fishing_pressure_observations')->where('session_id', $id)->value('sync_seq');
    expect($seq)->toBeGreaterThan($before->sync_seq);
    expect($history->apply($this->owner, 'fishing_event', $event, 2, $wire['event'])->status)->toBe(SyncStatus::Applied);
    expect(DB::table('fishing_pressure_observations')->where('session_id', $id)->value('sync_seq'))->toBe($seq);
    app(PressureObservations::class)->rebuild($this->owner);
    expect(pressureData($id))->toBe($data);
    $projection = app(PressureProjection::class);
    expect($projection->at($data, new DateTimeImmutable('2026-12-03T09:00:00Z')))->toBeNull();
    expect($projection->at($data, new DateTimeImmutable('2026-12-03T10:02:00Z'))['catches'])->toBe([]);
});

it('withdraws encrypted contributions on revocation and does not regrant from stale devices', function (): void {
    [$id, $event, $wire] = pressureHistory($this->owner);
    app(PressureConsentSyncEntity::class)->changes($this->owner, 0, 100);
    expect(pressureConsent($this->owner, true, 1)->version)->toBe(2);
    expect(pressureConsent($this->owner, false, 1)->version)->toBe(3);
    $row = DB::table('fishing_pressure_observations')->where('session_id', $id)->first();
    expect($row->deleted)->toBeTrue()->and($row->payload_ciphertext)->toBeNull();
    expect(pressureConsent($this->owner, true, 2)->status)->toBe(SyncStatus::Conflict);
    $wire['event']['catch_details']['input']['quantity'] = 5;
    $wire['event']['catch_details']['input']['outcomes'] = null;
    app(FishingHistory::class)->apply($this->owner, 'fishing_event', $event, 1, $wire['event']);
    expect(DB::table('fishing_pressure_observations')->where('session_id', $id)->value('sync_seq'))->toBe($row->sync_seq);
    pressureConsent($this->owner, true, 3);
    expect(pressureData($id)['catches'][0]['quantity'])->toBe(5);
    $wire['session']['deleted'] = true;
    expect(app(FishingHistory::class)->apply($this->owner, 'fishing_session', $id, 1, $wire['session'])->status)->toBe(SyncStatus::Applied);
    expect(DB::table('fishing_pressure_observations')->where('session_id', $id)->value('payload_ciphertext'))->toBeNull();
});

it('withdraws a deleted catch without declaring the remaining empty journal a verified zero', function (): void {
    [$id, $event, $wire] = pressureHistory($this->owner);
    app(PressureConsentSyncEntity::class)->changes($this->owner, 0, 100);
    pressureConsent($this->owner, true, 1);
    $wire['event']['event']['deleted'] = true;
    $wire['event']['catch_details']['deleted'] = true;
    expect(app(FishingHistory::class)->apply($this->owner, 'fishing_event', $event, 1, $wire['event'], SyncAction::Delete)->status)->toBe(SyncStatus::Applied);
    $data = pressureData($id);
    expect($data['catches'])->toBe([])->and($data['verified_zero_catch'])->toBeFalse();
    $projection = app(PressureProjection::class);
    $data['ended_at'] = '2026-12-03T12:00:00Z';
    $data['session_status'] = 'completed';
    $beforeEnd = $projection->at($data, new DateTimeImmutable('2026-12-03T11:00:00Z'));
    expect($beforeEnd['session_status'])->toBe('active')->and($beforeEnd['ended_at'])->toBeNull();
});

it('does not copy free text disguised as species or a tackle category into observations', function (): void {
    [$id, $event, $wire] = pressureHistory($this->owner);
    $wire['session']['version'] = 1;
    $wire['event']['id'] = $event;
    $wire['event']['version'] = 1;
    $wire['event']['catch_details']['input']['species'] = ['scientific_name' => 'PRIVATE_SPECIES_CANARY'];
    $wire['event']['catch_details']['tackle_snapshots'] = [['category' => 'PRIVATE_TACKLE_CANARY']];
    $data = app(PressureProjection::class)->build($wire['session'], [$wire['event']]);
    expect(json_encode($data))->not->toContain('PRIVATE_SPECIES_CANARY', 'PRIVATE_TACKLE_CANARY');
});

it('never assigns moved catches to the initial waterbody or empty journals to verified zero', function (): void {
    $projection = new PressureProjection();
    [$id, $event, $wire] = pressureHistory($this->owner);
    $wire['session']['version'] = 1;
    $wire['event']['id'] = $event;
    $wire['event']['version'] = 1;
    $wire['event']['event']['place'] = ['source' => 'reported_unknown', 'point' => null];
    $data = $projection->build($wire['session'], [$wire['event']]);
    expect($data['catches'][0]['waterbody_id'])->toBeNull();
    $empty = $projection->build($wire['session'], []);
    expect($empty['catches'])->toBe([])->and($empty['verified_zero_catch'])->toBeFalse()->and($empty['effort_seconds'])->toBeNull();
});
