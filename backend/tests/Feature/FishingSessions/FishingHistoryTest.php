<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\FishingSessions\Application\FishingHistory;
use App\Modules\Media\Application\MediaStore;
use App\Modules\Media\Domain\CleanPhoto;
use App\Modules\Tackle\Application\TackleStore;
use App\Shared\Contracts\Sync\SyncStatus;
use App\Shared\Infrastructure\Sync\SyncService;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/** @return array<string,mixed> */
function fishingWireFixture(): array
{
    return json_decode(file_get_contents(base_path('tests/Fixtures/fishing-sync-v1.json')), true, flags: JSON_THROW_ON_ERROR);
}

beforeEach(function (): void {
    $this->wire = fishingWireFixture();
    $this->owner = User::factory()->create(['id' => $this->wire['owner_id']]);
    $this->history = app(FishingHistory::class);
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $this->owner->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    Http::preventStrayRequests();
});

it('accepts the canonical Dart wire and separates server CAS from all inner client revisions', function (): void {
    $session = $this->postJson('/api/v1/sessions', ['data' => $this->wire['session']])->assertOk()->assertHeader('Cache-Control', 'no-store, private')->assertJsonPath('data.version', 1)->assertJsonPath('data.session.version', 4)->json('data');
    $event = $this->postJson('/api/v1/catches', ['data' => $this->wire['event']])->assertOk()->assertJsonPath('data.version', 1)->assertJsonPath('data.event.version', 3)->assertJsonPath('data.catch_details.version', 7)->json('data');
    expect($event['catch_details']['input']['quantity'])->toBeNull();
    expect($event['catch_details']['input']['outcomes'])->toBeNull();
    expect($this->getJson('/api/v1/sessions/active')->assertOk()->json('data.id'))->toBe($session['id']);
    $this->getJson('/api/v1/sessions/' . $session['id'] . '/events')->assertOk()->assertJsonCount(1, 'data');
    $this->getJson('/api/v1/catches/' . $event['id'])->assertOk()->assertJsonPath('data.id', $event['id']);
    Http::assertNothingSent();
});

it('encrypts snapshots catch notes and place metadata at rest and sync replay', function (): void {
    $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session']);
    $this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], null, $this->wire['event']);
    $session = DB::table('fishing_sessions')->first();
    $event = DB::table('fishing_session_events')->first();
    expect($session->payload_ciphertext)->not->toContain('Synthetic offline fishing place');
    expect($event->payload_ciphertext)->not->toContain('Synthetic private catch');
    expect(array_keys((array) $event))->not->toContain('payload');
    $op = ['op_id' => (string) Str::uuid(), 'entity' => 'fishing_event', 'id' => $this->wire['event_id'], 'action' => 'upsert', 'base_version' => 1, 'data' => $this->wire['event']];
    $first = $this->postJson('/api/v1/sync/push', ['operations' => [$op]])->assertOk()->json();
    $this->postJson('/api/v1/sync/push', ['operations' => [$op]])->assertOk()->assertExactJson($first);
    expect(DB::table('sync_operations')->first()->result)->not->toContain('Synthetic private catch');
});

it('keeps immutable startup facts and requires exact CAS for edits', function (): void {
    $saved = $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session']);
    expect($this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session'])->version)->toBe(1);
    $changed = $this->wire['session'];
    $changed['session']['input']['place_name'] = 'different';
    expect($this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], 1, $changed)->code)->toBe('validation_failed');
    $ended = $this->wire['session'];
    $ended['session']['ended_at'] = '2026-12-03T11:00:00Z';
    expect($this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], 1, $ended)->status)->toBe(SyncStatus::Applied);
    $conflict = $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], 1, $this->wire['session']);
    expect($conflict->status)->toBe(SyncStatus::Conflict)->and($conflict->record['session']['ended_at'])->toBe('2026-12-03T11:00:00Z');
    expect($saved->record['session']['initial_snapshot'])->toBe($this->wire['session']['session']['initial_snapshot']);
});

it('never reveals or edits another owner through REST sync child or media identities', function (): void {
    $other = User::factory()->create();
    $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session']);
    $this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], null, $this->wire['event']);
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $other->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $this->getJson('/api/v1/sessions/' . $this->wire['session_id'])->assertNotFound();
    $this->getJson('/api/v1/catches/' . $this->wire['event_id'])->assertNotFound();
    $this->getJson('/api/v1/sessions/' . $this->wire['session_id'] . '/events')->assertNotFound();
    $foreign = $this->wire['session'];
    $foreign['session']['owner_id'] = $other->id;
    expect($this->history->apply($other->id, 'fishing_session', $this->wire['session_id'], null, $foreign)->code)->toBe('not_found');
    $new = $this->wire['event'];
    $new['event']['owner_id'] = $other->id;
    $new['event']['id'] = (string) Str::uuid();
    $new['catch_details'] = null;
    expect($this->history->apply($other->id, 'fishing_event', $new['event']['id'], null, $new)->code)->toBe('not_found');
    expect(array_values(array_filter(app(SyncService::class)->pull($other->id, 0, 200)['changes'], fn($change): bool => in_array($change->entity, ['fishing_session', 'fishing_event', 'fishing_place_photo'], true))))->toBe([]);
});

it('returns a typed active conflict and resolves both histories atomically with explicit choice', function (): void {
    $first = $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session']);
    $second = $this->wire['session'];
    $second['session']['id'] = (string) Str::uuid();
    $conflict = $this->history->apply($this->owner->id, 'fishing_session', $second['session']['id'], null, $second);
    expect($conflict->code)->toBe('session_active_conflict')->and($conflict->version)->toBe(0)->and($conflict->record['active_conflict'])->toBeTrue()->and($conflict->record['active']['id'])->toBe($first->record['id']);
    expect(DB::table('fishing_sessions')->count())->toBe(1);
    $choice = ['selected_id' => $second['session']['id'], 'sessions' => [['id' => $first->record['id'], 'base_version' => 1, 'data' => $this->wire['session']], ['id' => $second['session']['id'], 'base_version' => null, 'data' => $second]], 'ended_at' => '2026-12-03T12:00:00Z'];
    $this->postJson('/api/v1/sessions/resolve-active', $choice)->assertOk()->assertJsonCount(2, 'data.records');
    expect(DB::table('fishing_sessions')->whereNull('ended_at')->count())->toBe(1);
    expect($this->history->active($this->owner->id)['id'])->toBe($second['session']['id']);
    expect($this->history->get($this->owner->id, 'fishing_session', $first->record['id'])['session']['initial_snapshot'])->toBe($this->wire['session']['session']['initial_snapshot']);
    $this->postJson('/api/v1/sessions/resolve-active', $choice)->assertOk();
    expect(DB::table('fishing_sessions')->count())->toBe(2);
});

it('rolls back active choice if completion predates existing children', function (): void {
    $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session']);
    $this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], null, $this->wire['event']);
    $second = $this->wire['session'];
    $second['session']['id'] = (string) Str::uuid();
    $choice = ['selected_id' => $second['session']['id'], 'sessions' => [['id' => $this->wire['session_id'], 'base_version' => 1, 'data' => $this->wire['session']], ['id' => $second['session']['id'], 'base_version' => null, 'data' => $second]], 'ended_at' => '2026-12-03T10:01:00Z'];
    $this->postJson('/api/v1/sessions/resolve-active', $choice)->assertUnprocessable();
    expect(DB::table('fishing_sessions')->count())->toBe(1)->and($this->history->active($this->owner->id)['id'])->toBe($this->wire['session_id']);
});

it('accepts same ordinal independent UUIDs and offline quick events before completed delivery', function (): void {
    $data = $this->wire['session'];
    $data['session']['ended_at'] = '2026-12-03T11:00:00Z';
    $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $data);
    $event = $this->wire['event'];
    expect($this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], null, $event)->status)->toBe(SyncStatus::Applied);
    $event['event']['id'] = (string) Str::uuid();
    $event['catch_details']['event_id'] = $event['event']['id'];
    $event['origin_device_id'] = (string) Str::uuid();
    expect($this->history->apply($this->owner->id, 'fishing_event', $event['event']['id'], null, $event)->status)->toBe(SyncStatus::Applied);
    expect(DB::table('fishing_session_events')->count())->toBe(2);
    $event['event']['id'] = (string) Str::uuid();
    $event['catch_details'] = null;
    $event['event']['recorded_at'] = '2026-12-03T12:00:00Z';
    $event['mutation_recorded_at'] = '2026-12-03T12:00:00Z';
    expect($this->history->apply($this->owner->id, 'fishing_event', $event['event']['id'], null, $event)->code)->toBe('validation_failed');
    $event['event']['origin'] = 'catch_details';
    $event['event']['late_entry'] = true;
    expect($this->history->apply($this->owner->id, 'fishing_event', $event['event']['id'], null, $event)->status)->toBe(SyncStatus::Applied);
});

it('preserves delete edit conflict and allows only explicit matching tombstone CAS restoration', function (): void {
    $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session']);
    $this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], null, $this->wire['event']);
    $deleted = $this->wire['deleted_event'];
    expect($this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], 1, $deleted)->version)->toBe(2);
    $edit = $this->wire['event'];
    $edit['catch_details']['input']['notes'] = 'Retained manual edit';
    $edit['catch_details']['updated_at'] = '2026-12-03T10:08:00Z';
    $edit['mutation_recorded_at'] = '2026-12-03T10:08:00Z';
    $conflict = $this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], 1, $edit);
    expect($conflict->status)->toBe(SyncStatus::Conflict)->and($conflict->record['event']['deleted'])->toBeTrue();
    $pull = $this->history->changes($this->owner->id, 'fishing_event', 0, 10);
    expect($pull[0]->deleted)->toBeTrue()->and($pull[0]->data['event']['deleted'])->toBeTrue()->and($pull[0]->data['catch_details']['event_id'])->toBe($this->wire['event_id']);
    $restored = $this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], 2, $edit);
    expect($restored->status)->toBe(SyncStatus::Applied)->and($restored->version)->toBe(3)->and($restored->record['catch_details']['input']['notes'])->toBe('Retained manual edit');
});

it('does not infer fish quantities outcomes or effort and accepts empty manual notes and individual actuals', function (): void {
    $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session']);
    $event = $this->wire['event'];
    $event['catch_details']['input']['notes'] = '';
    $event['catch_details']['input']['individuals'] = [['id' => (string) Str::uuid(), 'actual_length_m' => 0.4, 'actual_weight_kg' => null, 'length_type' => 'TL']];
    $event['catch_details']['input']['outcomes'] = ['retained' => 1, 'released' => 2, 'unknown' => 0];
    $result = $this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], null, $event);
    expect($result->status)->toBe(SyncStatus::Applied)->and($result->record['catch_details']['input']['quantity'])->toBeNull()->and($result->record['catch_details']['input']['group_total_weight_kg'])->toBeNull()->and($result->record['catch_details']['input']['notes'])->toBe('');
});

it('rejects invalid identity timestamps source shape and measurements before writes', function (Closure $mutate): void {
    $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session']);
    $data = $this->wire['event'];
    $mutate($data);
    expect($this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], null, $data)->code)->toBe('validation_failed');
    expect(DB::table('fishing_session_events')->count())->toBe(0);
})->with([
    'foreign owner' => [function (array &$d): void {
        $d['event']['owner_id'] = (string) Str::uuid();
    }],
    'local timestamp' => [function (array &$d): void {
        $d['event']['occurred_at'] = '2026-12-03T10:05:00';
    }],
    'invalid calendar' => [function (array &$d): void {
        $d['event']['occurred_at'] = '2026-02-31T10:05:00Z';
    }],
    'future mutation ordering' => [function (array &$d): void {
        $d['mutation_recorded_at'] = '2026-12-03T09:00:00Z';
    }],
    'extra private route' => [function (array &$d): void {
        $d['event']['route'] = [[1, 2]];
    }],
    'forged details identity' => [function (array &$d): void {
        $d['catch_details']['event_id'] = (string) Str::uuid();
    }],
    'wrong mixed sum' => [function (array &$d): void {
        $d['catch_details']['input']['quantity'] = 2;
        $d['catch_details']['input']['outcomes'] = ['retained' => 1, 'released' => 0, 'unknown' => 0];
    }],
    'negative weight' => [function (array &$d): void {
        $d['catch_details']['input']['group_total_weight_kg'] = -1;
    }],
    'false AI shape' => [function (array &$d): void {
        $d['catch_details']['ai_snapshot'] = ['schema_version' => 'forged'];
    }],
    'unknown length type' => [function (array &$d): void {
        $d['catch_details']['input']['individuals'] = [['id' => (string) Str::uuid(), 'actual_length_m' => 0.4, 'length_type' => 'guess']];
    }],
]);

it('protects ready catch photos from tackle deletion without uploading local-only photo IDs', function (): void {
    Storage::fake('media-private');
    $media = (string) Str::uuid();
    $clean = new CleanPhoto('synthetic', 'image/jpeg', 1, 1);
    app(MediaStore::class)->upload($this->owner->id, $media, 'catch', str_repeat('a', 64), str_repeat('b', 64), $clean, $clean);
    $tackle = app(TackleStore::class)->create($this->owner->id, (string) Str::uuid(), ['category' => 'hooks', 'name' => 'Shared', 'photo_ids' => [$media]])['record'];
    $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session']);
    $event = $this->wire['event'];
    $local = (string) Str::uuid();
    $event['catch_details']['input']['photo_ids'] = [$media, $local];
    $event['photo_ids'] = [$media];
    expect($this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], null, $event)->status)->toBe(SyncStatus::Applied);
    $outcome = app(TackleStore::class)->delete($this->owner->id, $tackle['id'], $tackle['version'], true);
    expect($outcome['retained_photo_ids'])->toBe([$media])->and($outcome['deleted_photo_ids'])->toBe([]);
    expect(DB::table('media')->count())->toBe(1)->and(DB::table('fishing_media_links')->pluck('media_id')->all())->toBe([$media]);
    $deleted = $event;
    $deleted['event']['deleted'] = true;
    $deleted['catch_details']['deleted'] = true;
    $deleted['mutation_recorded_at'] = '2026-12-03T10:07:00Z';
    $this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], 1, $deleted);
    expect(app(MediaStore::class)->owns($this->owner->id, $media))->toBeTrue();
});

it('returns retriable missing-parent error and rejects foreign ready media without disclosure', function (): void {
    $this->postJson('/api/v1/catches', ['data' => $this->wire['event']])->assertStatus(503)->assertJsonPath('code', 'session_dependency_pending');
    $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session']);
    Storage::fake('media-private');
    $foreign = (string) Str::uuid();
    $other = User::factory()->create();
    $clean = new CleanPhoto('synthetic', 'image/jpeg', 1, 1);
    app(MediaStore::class)->upload($other->id, $foreign, 'catch', str_repeat('a', 64), str_repeat('b', 64), $clean, $clean);
    $event = $this->wire['event'];
    $event['catch_details']['input']['photo_ids'] = [$foreign];
    $event['photo_ids'] = [$foreign];
    expect($this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], null, $event)->code)->toBe('validation_failed');
    expect(DB::table('fishing_session_events')->count())->toBe(0);
});

it('cascades owner deletion without removing another owners history', function (): void {
    $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session']);
    $this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], null, $this->wire['event']);
    DB::table('users')->where('id', $this->owner->id)->delete();
    expect(DB::table('fishing_sessions')->count())->toBe(0)->and(DB::table('fishing_session_events')->count())->toBe(0)->and(DB::table('fishing_media_links')->count())->toBe(0);
});


it('retains empty and numeric-key objects in immutable cached facts and replay', function (): void {
    $data = $this->wire['session'];
    $data['session']['initial_snapshot']['sections']['weather'] = ['status' => 'cached', 'data' => (object) ['empty' => (object) [], 'numeric' => (object) ['0' => (object) []], 'list' => []], 'cached_at' => '2026-12-03T09:00:00Z', 'scope' => (object) [], 'reason' => null];
    $this->postJson('/api/v1/sessions', ['data' => $data])->assertOk();
    $this->postJson('/api/v1/sessions', ['data' => $data])->assertOk();
    $reply = $this->getJson('/api/v1/sessions/' . $this->wire['session_id'])->assertOk();
    $decoded = json_decode($reply->getContent(), false, flags: JSON_THROW_ON_ERROR);
    $facts = $decoded->data->session->initial_snapshot->sections->weather;
    expect($facts->scope)->toBeInstanceOf(stdClass::class)->and($facts->data->empty)->toBeInstanceOf(stdClass::class)->and($facts->data->numeric)->toBeInstanceOf(stdClass::class)->and($facts->data->numeric->{'0'})->toBeInstanceOf(stdClass::class)->and($facts->data->list)->toBe([]);
    $changed = $data;
    $changed['session']['initial_snapshot']['sections']['weather']['data']->empty = [];
    $this->patchJson('/api/v1/sessions/' . $this->wire['session_id'], ['base_version' => 1, 'data' => $changed])->assertUnprocessable();
});

it('rejects snapshot arrays pretending to be map fields before they poison pull', function (): void {
    $data = $this->wire['session'];
    $data['session']['initial_snapshot']['sections']['weather'] = ['status' => 'cached', 'data' => [], 'cached_at' => null, 'scope' => [], 'reason' => null];
    $this->postJson('/api/v1/sessions', ['data' => $data])->assertUnprocessable();
    expect(DB::table('fishing_sessions')->count())->toBe(0);
});

it('stores automatic completion and its report atomically without inventing verified GPS', function (): void {
    $waterbody = (string) Str::uuid();
    $data = $this->wire['session'];
    $data['session']['input']['waterbody_id'] = $waterbody;
    $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $data);
    $digest = str_repeat('c', 64);
    $revision = hash('sha256', json_encode([$waterbody, 'lake', 'hydrolakes-v10', 'synthetic-source', $digest], JSON_UNESCAPED_SLASHES));
    $data['session']['ended_at'] = '2026-12-03T10:40:00Z';
    $data['completion_evidence'] = ['schema_version' => 'fishing-auto-completion/v1', 'origin' => 'auto_distance', 'owner_id' => $this->owner->id, 'session_id' => $this->wire['session_id'], 'version' => 2, 'run_id' => (string) Str::uuid(), 'waterbody_id' => $waterbody, 'kind' => 'lake', 'basis' => 'mapped_source_contour', 'candidate_at' => '2026-12-03T10:10:00Z', 'observed_at' => '2026-12-03T10:40:00Z', 'received_at' => '2026-12-03T10:40:00Z', 'detected_at' => '2026-12-03T10:40:00Z', 'waiting_seconds' => 1800, 'revision' => $revision, 'geometry_sha256' => $digest, 'source_id' => 'hydrolakes-v10', 'source_record' => 'synthetic-source', 'distance_m' => 1500.0, 'accuracy_m' => 10.0, 'threshold_m' => 1000.0];
    $bad = $data;
    $bad['completion_evidence']['latitude'] = 1;
    expect($this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], 1, $bad)->code)->toBe('validation_failed');
    expect($this->history->active($this->owner->id))->not->toBeNull();
    $saved = $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], 1, $data);
    expect($saved->status)->toBe(SyncStatus::Applied)->and($saved->record['completion_evidence']['detected_at'])->toBe($saved->record['session']['ended_at']);
    $bad = $data;
    $bad['completion_evidence']['distance_m'] = 2000.0;
    expect($this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], 2, $bad)->code)->toBe('validation_failed');
});

it('syncs place photo links without upload and protects a shared ready photo until explicit unlink', function (): void {
    $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session']);
    $id = (string) Str::uuid();
    $media = (string) Str::uuid();
    $photo = ['photo' => ['schema_version' => 'fishing-place-photo/v1', 'id' => $id, 'owner_id' => $this->owner->id, 'session_id' => $this->wire['session_id'], 'media_id' => $media, 'version' => 3, 'local_processed_sha256' => str_repeat('a', 64), 'canonical_source_sha256' => null, 'linked_at' => '2026-12-03T10:05:00Z', 'source' => 'camera', 'deleted' => false], 'media_id' => null];
    expect($this->history->apply($this->owner->id, 'fishing_place_photo', $id, null, $photo)->status)->toBe(SyncStatus::Applied);
    expect(DB::table('media')->count())->toBe(0)->and(DB::table('fishing_media_links')->count())->toBe(0);
    Storage::fake('media-private');
    $clean = new CleanPhoto('synthetic', 'image/jpeg', 1, 1);
    app(MediaStore::class)->upload($this->owner->id, $media, 'place', str_repeat('a', 64), str_repeat('b', 64), $clean, $clean);
    $photo['media_id'] = $media;
    expect($this->history->apply($this->owner->id, 'fishing_place_photo', $id, 1, $photo)->version)->toBe(2);
    expect(DB::table('fishing_media_links')->count())->toBe(1);
    $photo['photo']['deleted'] = true;
    $photo['photo']['version'] = 4;
    expect($this->history->apply($this->owner->id, 'fishing_place_photo', $id, 2, $photo)->version)->toBe(3);
    expect(DB::table('fishing_media_links')->count())->toBe(0)->and(app(MediaStore::class)->owns($this->owner->id, $media))->toBeTrue();
    $change = $this->history->changes($this->owner->id, 'fishing_place_photo', 0, 10)[0];
    expect($change->deleted)->toBeTrue()->and($change->data['photo']['deleted'])->toBeTrue();
});

it('never drops existing catch details or splits a catch tombstone from its event', function (): void {
    $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $this->wire['session']);
    $this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], null, $this->wire['event']);
    $missing = $this->wire['event'];
    $missing['catch_details'] = null;
    expect($this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], 1, $missing)->code)->toBe('validation_failed');
    $split = $this->wire['event'];
    $split['event']['deleted'] = true;
    expect($this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], 1, $split)->code)->toBe('validation_failed');
    expect($this->history->get($this->owner->id, 'fishing_event', $this->wire['event_id'])['catch_details']['input']['notes'])->toBe($this->wire['event']['catch_details']['input']['notes']);
});

it('preserves device text whitespace and empty strings through actual REST and sync HTTP writes', function (bool $sync): void {
    $session = $this->wire['session'];
    $session['session']['input']['place_name'] = "  PRIVATE_PLACE_CANARY\n ";
    $session['session']['initial_snapshot']['sections']['weather'] = ['status' => 'cached', 'data' => (object) ['source_text' => "  PRIVATE_SOURCE_CANARY\n ", 'empty' => '', 'nested' => (object) ['empty' => '', 'spaced' => ' value ']], 'cached_at' => '2026-12-03T09:00:00Z', 'scope' => (object) [], 'reason' => null];
    $event = $this->wire['event'];
    $event['catch_details']['input']['notes'] = '';
    if ($sync) {
        $operations = [['op_id' => (string) Str::uuid(), 'entity' => 'fishing_session', 'id' => $this->wire['session_id'], 'action' => 'upsert', 'data' => $session], ['op_id' => (string) Str::uuid(), 'entity' => 'fishing_event', 'id' => $this->wire['event_id'], 'action' => 'upsert', 'data' => $event]];
        $first = $this->postJson('/api/v1/sync/push', ['operations' => $operations])->assertOk()->assertJsonPath('data.results.0.status', 'applied')->assertJsonPath('data.results.1.status', 'applied')->json();
        $this->postJson('/api/v1/sync/push', ['operations' => $operations])->assertOk()->assertExactJson($first);
    } else {
        $this->postJson('/api/v1/sessions', ['data' => $session])->assertOk();
        $this->postJson('/api/v1/catches', ['data' => $event])->assertOk();
    }
    $saved = $this->getJson('/api/v1/sessions/' . $this->wire['session_id'])->assertOk();
    expect($saved->json('data.session.input.place_name'))->toBe("  PRIVATE_PLACE_CANARY\n ");
    expect($saved->json('data.session.initial_snapshot.sections.weather.data.source_text'))->toBe("  PRIVATE_SOURCE_CANARY\n ");
    expect($saved->json('data.session.initial_snapshot.sections.weather.data.empty'))->toBe('');
    expect($saved->json('data.session.initial_snapshot.sections.weather.data.nested.empty'))->toBe('');
    expect($saved->json('data.session.initial_snapshot.sections.weather.data.nested.spaced'))->toBe(' value ');
    expect($this->getJson('/api/v1/catches/' . $this->wire['event_id'])->assertOk()->json('data.catch_details.input.notes'))->toBe('');
})->with(['REST' => [false], 'sync' => [true]]);

it('accepts only optional null versus absent place context while keeping the original immutable input', function (bool $explicitNull): void {
    $data = $this->wire['session'];
    if (! $explicitNull) {
        unset($data['session']['input']['place_context']);
    }
    $original = $data['session']['input'];
    expect($this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $data)->status)->toBe(SyncStatus::Applied);
    if ($explicitNull) {
        unset($data['session']['input']['place_context']);
    } else {
        $data['session']['input']['place_context'] = null;
    }
    $data['session']['ended_at'] = '2026-12-03T11:00:00Z';
    $saved = $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], 1, $data);
    expect($saved->status)->toBe(SyncStatus::Applied)->and($saved->record['session']['input'])->toBe($original);
    $changed = $data;
    $changed['session']['input']['place_context'] = 'photo';
    expect($this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], 2, $changed)->code)->toBe('validation_failed');
})->with(['original explicit null' => [true], 'original absent' => [false]]);

it('accepts equivalent UTC spellings of immutable wrapper times while preserving original documents', function (): void {
    $session = $this->wire['session'];
    $session['session']['started_at'] = '2026-12-03T10:00:00Z';
    $session['session']['initial_snapshot']['captured_at'] = '2026-12-03T10:00:00Z';
    $session['session']['initial_snapshot']['sections']['weather']['cached_at'] = '2026-12-03T09:00:00Z';
    $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], null, $session);
    $event = $this->wire['event'];
    $event['event']['occurred_at'] = '2026-12-03T10:05:00Z';
    $event['event']['recorded_at'] = '2026-12-03T10:05:00Z';
    $event['catch_details']['created_at'] = '2026-12-03T10:05:00Z';
    $this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], null, $event);
    $changed = $event;
    foreach (['occurred_at', 'recorded_at'] as $key) {
        $changed['event'][$key] = '2026-12-03T10:05:00.000Z';
    }
    $changed['catch_details']['created_at'] = '2026-12-03T10:05:00.000Z';
    $changed['catch_details']['input']['notes'] = 'Explicit new note';
    $saved = $this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], 1, $changed);
    expect($saved->status)->toBe(SyncStatus::Applied)->and($saved->record['event']['occurred_at'])->toBe('2026-12-03T10:05:00Z')->and($saved->record['catch_details']['created_at'])->toBe('2026-12-03T10:05:00Z');
    $changedSession = $session;
    $changedSession['session']['started_at'] = '2026-12-03T10:00:00.000Z';
    $changedSession['session']['initial_snapshot']['captured_at'] = '2026-12-03T10:00:00.000Z';
    $changedSession['session']['initial_snapshot']['sections']['weather']['cached_at'] = '2026-12-03T09:00:00.000Z';
    $changedSession['session']['ended_at'] = '2026-12-03T11:00:00Z';
    $savedSession = $this->history->apply($this->owner->id, 'fishing_session', $this->wire['session_id'], 1, $changedSession);
    expect($savedSession->status)->toBe(SyncStatus::Applied)->and($savedSession->record['session']['initial_snapshot'])->toBe($session['session']['initial_snapshot'])->and($savedSession->record['session']['started_at'])->toBe('2026-12-03T10:00:00Z');
    $photoId = (string) Str::uuid();
    $photo = ['photo' => ['schema_version' => 'fishing-place-photo/v1', 'id' => $photoId, 'owner_id' => $this->owner->id, 'session_id' => $this->wire['session_id'], 'media_id' => (string) Str::uuid(), 'version' => 1, 'local_processed_sha256' => str_repeat('a', 64), 'canonical_source_sha256' => null, 'linked_at' => '2026-12-03T10:05:00Z', 'source' => 'camera', 'deleted' => false], 'media_id' => null];
    $this->history->apply($this->owner->id, 'fishing_place_photo', $photoId, null, $photo);
    $photo['photo']['linked_at'] = '2026-12-03T10:05:00.000Z';
    $photo['photo']['deleted'] = true;
    $savedPhoto = $this->history->apply($this->owner->id, 'fishing_place_photo', $photoId, 1, $photo);
    expect($savedPhoto->status)->toBe(SyncStatus::Applied)->and($savedPhoto->record['photo']['linked_at'])->toBe('2026-12-03T10:05:00Z');
});

it('soft deletes an entire session while retaining its encrypted history and children', function (): void {
    $id = $this->wire['session_id'];
    $this->history->apply($this->owner->id, 'fishing_session', $id, null, $this->wire['session']);
    $this->history->apply($this->owner->id, 'fishing_event', $this->wire['event_id'], null, $this->wire['event']);
    $data = [...$this->wire['session'], 'deleted' => true];
    $result = $this->history->apply($this->owner->id, 'fishing_session', $id, 1, $data);
    expect($result->status)->toBe(SyncStatus::Applied);
    expect(DB::table('fishing_sessions')->where('id', $id)->value('deleted'))->toBeTrue();
    expect(DB::table('fishing_session_events')->where('session_id', $id)->count())->toBe(1);
    expect($result->record['session'])->toBe($this->wire['session']['session']);
    $this->getJson('/api/v1/sessions')->assertOk()->assertJsonCount(0, 'data');
    $this->getJson('/api/v1/sessions/active')->assertOk()->assertJsonPath('data', null);
    $changes = $this->history->changes($this->owner->id, 'fishing_session', 0, 100);
    expect($changes[0]->deleted)->toBeTrue();
    expect($this->history->apply($this->owner->id, 'fishing_session', $id, $result->version, $this->wire['session'])->status)->toBe(SyncStatus::Conflict);
    $other = User::factory()->create();
    expect($this->history->apply($other->id, 'fishing_session', $id, $result->version, $data)->code)->toBe('not_found');
});

it('requires CAS for session deletion and retains unsynced deleted sessions without activating them', function (): void {
    $id = $this->wire['session_id'];
    $this->history->apply($this->owner->id, 'fishing_session', $id, null, $this->wire['session']);
    $data = [...$this->wire['session'], 'deleted' => true];
    expect($this->history->apply($this->owner->id, 'fishing_session', $id, 99, $data)->status)->toBe(SyncStatus::Conflict);
    expect(DB::table('fishing_sessions')->where('id', $id)->value('deleted'))->toBeFalse();
    $newId = (string) Str::uuid();
    $data['session']['id'] = $newId;
    expect($this->history->apply($this->owner->id, 'fishing_session', $newId, null, $data)->status)->toBe(SyncStatus::Applied);
    expect(DB::table('fishing_sessions')->where('id', $newId)->value('deleted'))->toBeTrue();
    expect($this->history->active($this->owner->id)['id'])->toBe($id);
});
