<?php

declare(strict_types=1);

namespace App\Modules\Auth\Infrastructure\Notifications;

use Carbon\CarbonImmutable;
use Illuminate\Bus\Queueable;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Notifications\Messages\MailMessage;
use Illuminate\Notifications\Notification;

/**
 * Account deletion lifecycle e-mails: scheduled, cancelled, completed.
 */
final class AccountDeletionNotification extends Notification implements ShouldQueue
{
    use Queueable;

    public const string SCHEDULED = 'scheduled';

    public const string CANCELLED = 'cancelled';

    public const string COMPLETED = 'completed';

    public function __construct(
        public readonly string $stage,
        public readonly ?CarbonImmutable $scheduledFor = null,
    ) {
        $this->onQueue('critical');
        $this->afterCommit();
    }

    /**
     * @return list<string>
     */
    public function via(object $notifiable): array
    {
        return ['mail'];
    }

    public function toMail(object $notifiable): MailMessage
    {
        $key = 'auth::messages.deletion.' . $this->stage;
        $date = '';

        if ($this->scheduledFor !== null) {
            $localized = $this->scheduledFor->locale(app()->getLocale());
            $date = $localized instanceof CarbonImmutable ? $localized->isoFormat('LL') : $this->scheduledFor->toDateString();
        }

        return (new MailMessage())
            ->subject(__($key . '.subject'))
            ->greeting(__('auth::messages.code.greeting'))
            ->salutation(__('auth::messages.code.salutation'))
            ->line(__($key . '.body', ['date' => $date]));
    }
}
