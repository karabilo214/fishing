<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application;

use App\Modules\Auth\Contracts\Events\AccountDeleting;
use App\Modules\Auth\Domain\DeletionGracePolicy;
use App\Modules\Auth\Domain\Enums\CodePurpose;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\Auth\Infrastructure\Notifications\AccountDeletionNotification;
use App\Shared\Contracts\Audit\AuditTrail;
use App\Shared\Contracts\Billing\SubscriptionHistory;
use Carbon\CarbonImmutable;
use Illuminate\Contracts\Events\Dispatcher;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Notification;

/**
 * Account deletion with a grace period (spec §7, §29, AC-020; ADR-0005).
 */
final readonly class AccountDeletion
{
    public function __construct(
        private ConnectionInterface $db,
        private OneTimeCodes $codes,
        private CodeSender $sender,
        private SessionManager $sessions,
        private SubscriptionHistory $subscriptions,
        private Dispatcher $events,
        private AuditTrail $audit,
    ) {}

    public function sendCode(User $user): void
    {
        $this->sender->send($user, CodePurpose::DeleteAccount);
    }

    /**
     * Schedules the deletion, turns off auto-renewal and signs the account out everywhere.
     */
    public function confirm(User $user, string $code): CarbonImmutable
    {
        $this->codes->consume($user, CodePurpose::DeleteAccount, $code);

        $now = CarbonImmutable::now();
        $scheduledFor = DeletionGracePolicy::scheduledFor(
            $now,
            $this->subscriptions->hadSubscription($user->id),
            $this->subscriptions->activeUntil($user->id),
        );

        $this->subscriptions->cancelAutoRenewal($user->id);

        $this->db->transaction(function () use ($user, $now, $scheduledFor): void {
            $user->deletion_requested_at = $now;
            $user->deletion_scheduled_for = $scheduledFor;
            $user->save();

            $this->sessions->revokeAll($user);
            $this->audit->record('account.deletion.requested', 'user', $user->id, ['scheduled_for' => $scheduledFor->toAtomString()]);
            $user->notify(new AccountDeletionNotification(AccountDeletionNotification::SCHEDULED, $scheduledFor));
        });

        return $scheduledFor;
    }

    /**
     * Signing in during the grace period cancels the deletion.
     *
     * @return bool true if a pending deletion was cancelled
     */
    public function cancelIfPending(User $user): bool
    {
        if (! $user->isDeletionPending()) {
            return false;
        }

        $user->deletion_requested_at = null;
        $user->deletion_scheduled_for = null;
        $user->save();

        $this->audit->record('account.deletion.cancelled', 'user', $user->id);
        $user->notify(new AccountDeletionNotification(AccountDeletionNotification::CANCELLED));

        return true;
    }

    /**
     * Deletes every account whose grace period is over. Run by the scheduler.
     *
     * @return int number of deleted accounts
     */
    public function purgeDue(): int
    {
        $deleted = 0;

        User::query()
            ->whereNotNull('deletion_scheduled_for')
            ->where('deletion_scheduled_for', '<=', CarbonImmutable::now())
            ->each(function (User $user) use (&$deleted): void {
                $deleted += $this->purge($user) ? 1 : 0;
            });

        return $deleted;
    }

    private function purge(User $user): bool
    {
        // A subscription renewed after the request (e.g. auto-renewal could not be cancelled) moves the date.
        $activeUntil = $this->subscriptions->activeUntil($user->id);

        if ($activeUntil !== null && CarbonImmutable::instance($activeUntil)->isFuture()) {
            $user->deletion_scheduled_for = CarbonImmutable::instance($activeUntil);
            $user->save();
            Log::warning('Account deletion postponed: subscription still active', ['user_id' => $user->id]);

            return false;
        }

        $email = $user->email;
        $locale = $user->locale;
        $userId = $user->id;

        $this->db->transaction(function () use ($user, $userId): void {
            $this->events->dispatch(new AccountDeleting($userId));
            // Rows of all modules referencing users are removed by ON DELETE CASCADE.
            $user->delete();
            $this->audit->record('account.deleted', 'user', $userId);
        });

        Notification::route('mail', $email)
            ->notify((new AccountDeletionNotification(AccountDeletionNotification::COMPLETED))->locale($locale));

        return true;
    }
}
