<?php

declare(strict_types=1);

use App\Modules\Auth\Application\AccountDeletion;
use App\Modules\Auth\Contracts\Events\AccountDeleting;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\Auth\Infrastructure\Notifications\AccountDeletionNotification;
use App\Modules\User\Domain\Models\Profile;
use App\Shared\Contracts\Billing\SubscriptionHistory;
use Carbon\CarbonImmutable;
use Illuminate\Notifications\AnonymousNotifiable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Event;
use Illuminate\Support\Facades\Notification;

/**
 * Subscription state for the tests (the real one comes with the Billing module).
 */
final class FakeSubscriptionHistory implements SubscriptionHistory
{
    public bool $had = false;

    public ?DateTimeImmutable $until = null;

    public int $autoRenewalCancelled = 0;

    public function hadSubscription(string $userId): bool
    {
        return $this->had;
    }

    public function activeUntil(string $userId): ?DateTimeImmutable
    {
        return $this->until;
    }

    public function cancelAutoRenewal(string $userId): void
    {
        $this->autoRenewalCancelled++;
    }
}

beforeEach(function (): void {
    Notification::fake();
    CarbonImmutable::setTestNow('2026-12-01T10:00:00Z');

    $this->subscriptions = new FakeSubscriptionHistory();
    $this->app->instance(SubscriptionHistory::class, $this->subscriptions);

    $this->user = User::factory()->create(['email' => 'angler@example.com', 'locale' => 'ru']);
    $this->login = fn() => $this->postJson('/api/v1/auth/login', [
        'email' => 'angler@example.com', 'password' => 'password', 'device' => device(),
    ]);
    $this->session = ($this->login)()->json('data');
    $this->headers = bearer($this->session['access_token']);

    $this->requestDeletion = function () {
        $this->postJson('/api/v1/auth/account/deletion/code', [], $this->headers)->assertStatus(202);

        return $this->postJson('/api/v1/auth/account/deletion', ['code' => lastCodeSentTo($this->user)], $this->headers);
    };
});

afterEach(function (): void {
    CarbonImmutable::setTestNow();
});

it('schedules deletion in 14 days for an account that never had a subscription and signs it out', function (): void {
    ($this->requestDeletion)()
        ->assertStatus(202)
        ->assertJsonPath('data.scheduled_for', '2026-12-15T10:00:00+00:00');

    expect($this->user->fresh()?->deletion_scheduled_for?->toAtomString())->toBe('2026-12-15T10:00:00+00:00');
    $this->getJson('/api/v1/auth/devices', $this->headers)->assertUnauthorized();
    $this->postJson('/api/v1/auth/token/refresh', ['refresh_token' => $this->session['refresh_token']])->assertUnauthorized();
    Notification::assertSentTo($this->user, AccountDeletionNotification::class, fn(AccountDeletionNotification $n): bool => $n->stage === 'scheduled');
});

it('waits 30 days after a past subscription', function (): void {
    $this->subscriptions->had = true;

    ($this->requestDeletion)()->assertJsonPath('data.scheduled_for', '2026-12-31T10:00:00+00:00');
});

it('waits until the end of an active subscription and turns off auto-renewal', function (): void {
    $this->subscriptions->had = true;
    $this->subscriptions->until = CarbonImmutable::parse('2027-01-20T00:00:00Z');

    ($this->requestDeletion)()->assertJsonPath('data.scheduled_for', '2027-01-20T00:00:00+00:00');

    expect($this->subscriptions->autoRenewalCancelled)->toBe(1);
});

it('rejects a wrong code', function (): void {
    $this->postJson('/api/v1/auth/account/deletion/code', [], $this->headers);
    $wrong = lastCodeSentTo($this->user) === '000000' ? '111111' : '000000';

    $this->postJson('/api/v1/auth/account/deletion', ['code' => $wrong], $this->headers)
        ->assertStatus(422)
        ->assertJsonPath('code', 'auth_invalid_code');

    expect($this->user->fresh()?->isDeletionPending())->toBeFalse();
});

it('cancels the deletion when the user signs in during the grace period', function (): void {
    ($this->requestDeletion)();
    CarbonImmutable::setTestNow('2026-12-10T10:00:00Z');

    ($this->login)()
        ->assertOk()
        ->assertJsonPath('data.account_deletion_cancelled', true)
        ->assertJsonPath('data.user.deletion_scheduled_for', null);

    expect($this->user->fresh()?->isDeletionPending())->toBeFalse();
    Notification::assertSentTo($this->user, AccountDeletionNotification::class, fn(AccountDeletionNotification $n): bool => $n->stage === 'cancelled');

    // A normal sign-in later does not report a cancellation.
    ($this->login)()->assertJsonPath('data.account_deletion_cancelled', false);
});

it('deletes the account and all its data when the grace period is over (AC-020)', function (): void {
    Event::fake([AccountDeleting::class]);
    $this->getJson('/api/v1/profile', $this->headers); // profile exists
    ($this->requestDeletion)();

    CarbonImmutable::setTestNow('2026-12-14T10:00:00Z');
    expect(app(AccountDeletion::class)->purgeDue())->toBe(0);

    CarbonImmutable::setTestNow('2026-12-15T10:00:01Z');
    expect(app(AccountDeletion::class)->purgeDue())->toBe(1);

    expect(User::query()->find($this->user->id))->toBeNull()
        ->and(Profile::query()->find($this->user->id))->toBeNull()
        ->and(DB::table('user_devices')->where('user_id', $this->user->id)->count())->toBe(0)
        ->and(DB::table('one_time_codes')->where('user_id', $this->user->id)->count())->toBe(0);

    Event::assertDispatched(AccountDeleting::class, fn(AccountDeleting $e): bool => $e->userId === $this->user->id);
    Notification::assertSentTo(
        new AnonymousNotifiable(),
        AccountDeletionNotification::class,
        fn(AccountDeletionNotification $n, array $channels, AnonymousNotifiable $to): bool => $n->stage === 'completed' && $to->routes['mail'] === 'angler@example.com',
    );
    ($this->login)()->assertUnauthorized();
});

it('postpones the deletion if the subscription is still active on the scheduled date', function (): void {
    ($this->requestDeletion)();
    // Auto-renewal could not be cancelled and the subscription was renewed.
    $this->subscriptions->until = CarbonImmutable::parse('2027-01-01T00:00:00Z');

    CarbonImmutable::setTestNow('2026-12-16T00:00:00Z');
    expect(app(AccountDeletion::class)->purgeDue())->toBe(0)
        ->and($this->user->fresh()?->deletion_scheduled_for?->toAtomString())->toBe('2027-01-01T00:00:00+00:00');
});

it('requires authentication', function (): void {
    $this->postJson('/api/v1/auth/account/deletion/code')->assertUnauthorized();
});
