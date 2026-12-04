<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\FishingSessions\Application\FishingHistory;
use App\Shared\Contracts\Sync\SyncStatus;
use Illuminate\Support\Str;

/** @return array<string, mixed> */
function completionPolicyWire(string $owner): array
{
    $wire = json_decode(file_get_contents(base_path('tests/Fixtures/fishing-sync-v1.json')), true, flags: JSON_THROW_ON_ERROR);
    $wire['session']['session']['owner_id'] = $owner;
    $wire['session']['session']['input']['waterbody_id'] = '90000000-0000-4000-8000-000000000001';

    return $wire;
}

/** @param array<string, mixed> $wire
 * @return array<string, mixed>
 */
function completionPolicyEnd(array $wire, string $time, bool $automatic): array
{
    $wire['session']['ended_at'] = $time;
    if ($automatic) {
        $waterbody = $wire['session']['input']['waterbody_id'];
        $digest = str_repeat('c', 64);
        $wire['completion_evidence'] = ['schema_version' => 'fishing-auto-completion/v1', 'origin' => 'auto_distance', 'owner_id' => $wire['session']['owner_id'], 'session_id' => $wire['session']['id'], 'version' => 2, 'run_id' => (string) Str::uuid(), 'waterbody_id' => $waterbody, 'kind' => 'lake', 'basis' => 'mapped_source_contour', 'candidate_at' => '2026-12-03T10:10:00Z', 'observed_at' => $time, 'received_at' => $time, 'detected_at' => $time, 'waiting_seconds' => 1800, 'revision' => hash('sha256', json_encode([$waterbody, 'lake', 'hydrolakes-v10', 'synthetic-source', $digest], JSON_UNESCAPED_SLASHES)), 'geometry_sha256' => $digest, 'source_id' => 'hydrolakes-v10', 'source_record' => 'synthetic-source', 'distance_m' => 1500, 'accuracy_m' => 10, 'threshold_m' => 1000];
    }

    return $wire;
}

it('retains the first accepted completion atomically even when a later arrival has an earlier timestamp', function (bool $firstAutomatic): void {
    $owner = User::factory()->create();
    $wire = completionPolicyWire($owner->id);
    $history = app(FishingHistory::class);
    $id = $wire['session_id'];
    expect($history->apply($owner->id, 'fishing_session', $id, null, $wire['session'])->status)->toBe(SyncStatus::Applied);
    $first = completionPolicyEnd($wire['session'], '2026-12-03T12:00:00Z', $firstAutomatic);
    $later = completionPolicyEnd($wire['session'], '2026-12-03T11:00:00Z', ! $firstAutomatic);
    expect($history->apply($owner->id, 'fishing_session', $id, 1, $first)->status)->toBe(SyncStatus::Applied);
    $conflict = $history->apply($owner->id, 'fishing_session', $id, 1, $later);
    expect($conflict->status)->toBe(SyncStatus::Conflict)
        ->and($conflict->version)->toBe(2)
        ->and($conflict->record['session']['ended_at'])->toBe($first['session']['ended_at'])
        ->and($conflict->record['completion_evidence'])->toBe($first['completion_evidence']);
    expect($history->apply($owner->id, 'fishing_session', $id, 2, $later)->code)->toBe('validation_failed');
    $saved = $history->get($owner->id, 'fishing_session', $id);
    expect($saved['version'])->toBe(2)->and($saved['session']['ended_at'])->toBe($first['session']['ended_at'])
        ->and($saved['completion_evidence'])->toBe($first['completion_evidence']);

    $event = $wire['event'];
    $event['event']['owner_id'] = $owner->id;
    $event['catch_details']['owner_id'] = $owner->id;
    $event['event']['origin'] = 'catch_details';
    $event['event']['late_entry'] = true;
    $event['event']['recorded_at'] = '2026-12-03T13:00:00Z';
    $event['mutation_recorded_at'] = '2026-12-03T13:00:00Z';
    $event['catch_details']['updated_at'] = '2026-12-03T13:00:00Z';
    expect($history->apply($owner->id, 'fishing_event', $wire['event_id'], null, $event)->status)->toBe(SyncStatus::Applied);
    expect($history->get($owner->id, 'fishing_event', $wire['event_id'])['catch_details']['input'])->toBe($event['catch_details']['input']);
    expect($history->get($owner->id, 'fishing_session', $id)['session']['ended_at'])->toBe($first['session']['ended_at']);
})->with(['manual then automatic' => false, 'automatic then manual' => true]);
