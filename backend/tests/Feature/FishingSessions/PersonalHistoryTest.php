<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Privacy\InputDisclosure;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\FishingSessions\Application\FishingHistory;
use App\Modules\FishingSessions\Application\Personalization\RelevantHistory;
use App\Shared\Contracts\FishingHistory\PersonalHistory;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Tests\Support\AiContractFixture as Fixture;

/** @return array{0:string,1:string} */
function personalSession(string $owner, ?string $waterbody, string $start = '2026-12-03T10:00:00Z', bool $photo = false, array $sample = [], ?string $target = null, ?string $category = null): array
{
    $wire = json_decode(file_get_contents(base_path('tests/Fixtures/fishing-sync-v1.json')), true, flags: JSON_THROW_ON_ERROR);
    $id = (string) Str::uuid();
    $eventId = (string) Str::uuid();
    $s = &$wire['session']['session'];
    $s['id'] = $id;
    $s['owner_id'] = $owner;
    $s['input']['waterbody_id'] = $waterbody;
    $s['input']['timezone'] = 'Europe/Helsinki';
    if ($sample !== []) {
        $s['initial_snapshot']['sections']['weather'] = ['status' => 'cached', 'data' => ['kind' => 'forecast', 'sample' => $sample], 'cached_at' => null, 'scope' => null, 'reason' => null];
    }
    if ($target !== null) {
        $s['input']['target_species'] = ['species_id' => (string) Str::uuid(), 'scientific_name' => $target, 'catalogue_version' => str_repeat('a', 64)];
    }
    $s['started_at'] = $start;
    $s['initial_snapshot']['captured_at'] = $start;
    $s['ended_at'] = (new DateTimeImmutable($start))->modify('+1 hour')->format('Y-m-d\TH:i:s\Z');
    $history = app(FishingHistory::class);
    expect($history->apply($owner, 'fishing_session', $id, null, $wire['session'])->code)->toBeNull();
    $event = &$wire['event'];
    $event['event']['id'] = $eventId;
    $event['event']['owner_id'] = $owner;
    $event['event']['session_id'] = $id;
    $event['event']['occurred_at'] = $start;
    $event['event']['recorded_at'] = $start;
    $event['catch_details']['event_id'] = $eventId;
    $event['catch_details']['owner_id'] = $owner;
    $event['catch_details']['session_id'] = $id;
    $event['catch_details']['created_at'] = $start;
    $event['catch_details']['updated_at'] = $start;
    $event['mutation_recorded_at'] = $start;
    if ($category !== null) {
        $tackle = (string) Str::uuid();
        $event['catch_details']['input']['tackle_ids'] = [$tackle];
        $event['catch_details']['tackle_snapshots'] = [['id' => $tackle, 'category' => $category]];
    }
    $event['catch_details']['input']['quantity'] = 3;
    $event['catch_details']['input']['photo_ids'] = $photo ? [(string) Str::uuid()] : [];
    expect($history->apply($owner, 'fishing_event', $eventId, null, $event)->code)->toBeNull();
    return [$id, $eventId];
}

beforeEach(function (): void {
    Http::preventStrayRequests();
    $this->owner = User::factory()->create();
    $this->waterbody = (string) Str::uuid();
    $this->request = new DailyFactsRequest($this->waterbody, '2026-12-04', 'Europe/Helsinki', new DateTimeImmutable('2026-12-04T12:00:00Z'), $this->owner->id);
    $this->history = app(PersonalHistory::class);
});

it('selects same waterbody before season then prefers similar season and limits the compact history', function (): void {
    $farSeason = personalSession($this->owner->id, $this->waterbody, '2026-06-03T10:00:00Z')[0];
    $sameSeason = personalSession($this->owner->id, $this->waterbody)[0];
    for ($i = 0; $i < 12; $i++) {
        personalSession($this->owner->id, (string) Str::uuid());
    }
    personalSession(User::factory()->create()->id, $this->waterbody);
    $records = $this->history->select($this->request, [], []);
    expect($records)->toHaveCount(RelevantHistory::LIMIT)
        ->and(array_slice(array_column($records, 'id'), 0, 2))->toBe([$sameSeason, $farSeason])
        ->and(strlen(json_encode($records, JSON_THROW_ON_ERROR)))->toBeLessThanOrEqual(RelevantHistory::MAX_BYTES);
    Http::assertNothingSent();
});

it('uses unuploaded local photo links preserves quantities and detects late edits deletion and owner changes', function (): void {
    [$withoutPhoto, $eventId] = personalSession($this->owner->id, $this->waterbody);
    [$withPhoto] = personalSession($this->owner->id, $this->waterbody, photo: true);
    $records = collect($this->history->select($this->request, [], []))->keyBy('id');
    $negative = $records[$withoutPhoto]['data'];
    expect($negative['negative_experience'])->toBeTrue()->and($negative['known_quantity_sum'])->toBe(3)
        ->and($records[$withPhoto]['data']['negative_experience'])->toBeFalse()
        ->and($negative['local_start_minute'])->toBe(720)
        ->and($this->history->matches($this->owner->id, $withoutPhoto, $this->waterbody, $negative))->toBeTrue()
        ->and($this->history->matches(User::factory()->create()->id, $withoutPhoto, $this->waterbody, $negative))->toBeFalse();
    $history = app(FishingHistory::class);
    $event = $history->get($this->owner->id, 'fishing_event', $eventId);
    unset($event['id'], $event['version'], $event['deleted']);
    $event['catch_details']['input']['photo_ids'] = [(string) Str::uuid()];
    expect($history->apply($this->owner->id, 'fishing_event', $eventId, 1, $event)->code)->toBeNull();
    expect($this->history->matches($this->owner->id, $withoutPhoto, $this->waterbody, $negative))->toBeFalse();
    $session = $history->get($this->owner->id, 'fishing_session', $withoutPhoto);
    unset($session['id'], $session['version']);
    $session['deleted'] = true;
    expect($history->apply($this->owner->id, 'fishing_session', $withoutPhoto, 1, $session)->code)->toBeNull();
    expect(array_column($this->history->select($this->request, [], []), 'id'))->not->toContain($withoutPhoto);
});

it('discloses only approved compact history through aliases and preserves the old privacy boundary', function (): void {
    [$id] = personalSession($this->owner->id, $this->waterbody, photo: true);
    $records = $this->history->select($this->request, [], []);
    $input = Fixture::input();
    $input['schema_version'] = PersonalHistory::INPUT_VERSION;
    $input['relevant_history'] = $records;
    $input = json_decode(Fixture::json($input), flags: JSON_THROW_ON_ERROR);
    $input->relevant_history[0]->data->notes = 'PRIVATE_HISTORY_CANARY';
    $input->relevant_history[0]->data->coordinates = [61.12, 24.34];
    $wire = (new InputDisclosure())->prepare($input)->json;
    expect($wire)->not->toContain($id, $this->owner->id, 'PRIVATE_HISTORY_CANARY', 'coordinates', 'revision')
        ->and(json_decode($wire, true)['relevant_history'][0]['id'])->toBe('history_1')
        ->and(json_decode($wire, true)['relevant_history'][0]['data']['negative_experience'])->toBeFalse();
    $input->schema_version = 'ai-input/v1';
    expect(fn() => (new InputDisclosure())->prepare($input))->toThrow(App\Shared\Contracts\Ai\AiDisclosureUnavailable::class);
});

it('excludes active future and guest history without starting an operation', function (): void {
    [$past] = personalSession($this->owner->id, $this->waterbody);
    personalSession($this->owner->id, $this->waterbody, '2026-12-05T10:00:00Z');
    $wire = json_decode(file_get_contents(base_path('tests/Fixtures/fishing-sync-v1.json')), true, flags: JSON_THROW_ON_ERROR);
    $wire['session']['session']['owner_id'] = $this->owner->id;
    app(FishingHistory::class)->apply($this->owner->id, 'fishing_session', $wire['session_id'], null, $wire['session']);
    expect(array_column($this->history->select($this->request, [], []), 'id'))->toBe([$past]);
    $anonymous = new DailyFactsRequest($this->waterbody, '2026-12-04', 'UTC', $this->request->collectedAt);
    expect($this->history->select($anonymous, [], []))->toBe([]);
    Http::assertNothingSent();
});

it('ranks known local time cyclically and retains unknown conditions instead of filling them', function (): void {
    [$morning] = personalSession($this->owner->id, $this->waterbody, '2026-12-03T04:00:00Z');
    [$evening] = personalSession($this->owner->id, $this->waterbody, '2026-12-03T20:00:00Z');
    $records = $this->history->select($this->request, [], [], new App\Shared\Contracts\FishingHistory\HistoryContext(localMinute: 23 * 60));
    expect(array_column($records, 'id'))->toBe([$evening, $morning])
        ->and((array) $records[0]['data']['conditions'])->toBe([])
        ->and($records[0]['data']['negative_experience'])->toBeTrue();
});

it('compares known forecast conditions then known species and tackle without confusing targets with catches', function (): void {
    [$cold] = personalSession($this->owner->id, $this->waterbody, sample: ['air_temperature_k' => 270.0]);
    [$warm] = personalSession($this->owner->id, $this->waterbody, sample: ['air_temperature_k' => 280.0]);
    $facts = ['sections' => ['weather' => ['status' => 'available', 'stale' => false, 'data' => ['hours' => [['air_temperature_k' => 280.0]]]]]];
    expect(array_column($this->history->select($this->request, $facts, []), 'id'))->toBe([$warm, $cold]);
    [$target] = personalSession($this->owner->id, $this->waterbody, target: 'Esox lucius');
    $records = $this->history->select($this->request, [], [], new App\Shared\Contracts\FishingHistory\HistoryContext(scientificName: 'Esox lucius'));
    expect($records[0]['id'])->toBe($target)->and($records[0]['data']['target_species'])->toBe('Esox lucius')
        ->and($records[0]['data']['caught_species'])->toBe([]);
    [$tackle] = personalSession($this->owner->id, $this->waterbody, category: 'lures');
    expect($this->history->select($this->request, [], ['lures'])[0]['id'])->toBe($tackle);
});
