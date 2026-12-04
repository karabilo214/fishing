<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Recommendation\Application\Feedback\FeedbackSyncEntity;
use App\Shared\Contracts\Ai\AiRegulationDecision;
use App\Shared\Contracts\Ai\CheckedAiAnswer;
use App\Shared\Contracts\Recommendation\RecommendationFeedbackTargets;
use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncStatus;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;

function feedbackAnswer(string $title = 'Try a slower retrieve'): CheckedAiAnswer
{
    return new CheckedAiAnswer(json_encode(['task_type' => 'DAILY_RECOMMENDATION', 'recommendations' => [['id' => 'a', 'title' => $title, 'reason' => 'Synthetic verified reason']]], JSON_THROW_ON_ERROR), AiRegulationDecision::Unknown, [], '2026-12-04T00:00:00Z', str_repeat('a', 64));
}

beforeEach(function (): void {
    Http::preventStrayRequests();
    $this->owner = User::factory()->create();
    $this->targets = app(RecommendationFeedbackTargets::class);
    $this->entity = app(FeedbackSyncEntity::class);
    $this->target = $this->targets->register($this->owner->id, feedbackAnswer(), 'v1')[0];
});

it('keeps targets stable on repeat and separates owners input and advice versions', function (): void {
    $first = $this->targets->register($this->owner->id, feedbackAnswer(), 'v1');
    expect($first)->toBe([$this->target]);
    expect($this->targets->register($this->owner->id, feedbackAnswer('Changed advice'), 'v1'))->not->toBe($first);
    expect($this->targets->register($this->owner->id, feedbackAnswer(), 'v2'))->not->toBe($first);
    $other = User::factory()->create();
    expect($this->targets->register($other->id, feedbackAnswer(), 'v1'))->not->toBe($first);
    expect(DB::table('recommendation_feedback')->where('id', $this->target)->value('advice_ciphertext'))->not->toContain('retrieve');
    Http::assertNothingSent();
});

it('accepts an offline first vote and requires CAS to revise it', function (): void {
    $op = fn(?int $version, string $response): SyncOperation => new SyncOperation((string) Str::uuid(), 'recommendation_feedback', $this->target, SyncAction::Upsert, $version, ['response' => $response]);
    $first = $this->entity->apply($this->owner->id, $op(null, 'helped'));
    expect($first->status)->toBe(SyncStatus::Applied)->and($first->record)->toBe(['response' => 'helped']);
    $conflict = $this->entity->apply($this->owner->id, $op(null, 'not_helped'));
    expect($conflict->status)->toBe(SyncStatus::Conflict)->and($conflict->record)->toBe(['response' => 'helped']);
    $changed = $this->entity->apply($this->owner->id, $op($first->version, 'not_tried'));
    expect($changed->status)->toBe(SyncStatus::Applied)->and($changed->record)->toBe(['response' => 'not_tried']);
});

it('rejects forged targets foreign ownership unsupported responses and target edits', function (): void {
    $other = User::factory()->create();
    $op = fn(string $id, array $data): SyncOperation => new SyncOperation((string) Str::uuid(), 'recommendation_feedback', $id, SyncAction::Upsert, null, $data);
    expect($this->entity->apply($other->id, $op($this->target, ['response' => 'helped']))->code)->toBe('not_found');
    expect($this->entity->apply($this->owner->id, $op((string) Str::uuid(), ['response' => 'helped']))->code)->toBe('not_found');
    foreach ([['response' => 'unknown'], ['response' => null], ['response' => 'helped', 'title' => 'forged']] as $data) {
        expect($this->entity->apply($this->owner->id, $op($this->target, $data))->code)->toBe('validation_failed');
    }
    expect($this->entity->changes($other->id, 0, 100))->toBe([]);
    expect($this->entity->changes($this->owner->id, 0, 100)[0]->data)->toBe(['response' => null]);
});

it('delivers through authenticated sync and replays a repeated push once', function (): void {
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $this->owner->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $operation = ['op_id' => (string) Str::uuid(), 'entity' => 'recommendation_feedback', 'id' => $this->target, 'action' => 'upsert', 'base_version' => null, 'data' => ['response' => 'not_helped']];
    $first = $this->postJson('/api/v1/sync/push', ['operations' => [$operation]])->assertOk()->json();
    $this->postJson('/api/v1/sync/push', ['operations' => [$operation]])->assertOk()->assertExactJson($first);
    expect(DB::table('recommendation_feedback')->where('id', $this->target)->value('version'))->toBe(2);
    Http::assertNothingSent();
});
