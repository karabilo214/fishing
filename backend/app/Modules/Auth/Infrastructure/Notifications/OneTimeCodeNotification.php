<?php

declare(strict_types=1);

namespace App\Modules\Auth\Infrastructure\Notifications;

use App\Modules\Auth\Domain\Enums\CodePurpose;
use Illuminate\Bus\Queueable;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Notifications\Messages\MailMessage;
use Illuminate\Notifications\Notification;

/**
 * Email with a one-time code, in the user's language.
 */
final class OneTimeCodeNotification extends Notification implements ShouldQueue
{
    use Queueable;

    public function __construct(
        public readonly string $code,
        public readonly CodePurpose $purpose,
        public readonly int $validMinutes,
    ) {
        $this->onQueue('critical');
        // Never send a code for an account whose creation was rolled back.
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
        $key = 'auth::messages.code.' . $this->purpose->value;

        return (new MailMessage())
            ->subject(__($key . '.subject', ['code' => $this->code]))
            ->greeting(__('auth::messages.code.greeting'))
            ->salutation(__('auth::messages.code.salutation'))
            ->line(__($key . '.intro'))
            ->line('**' . $this->code . '**')
            ->line(__('auth::messages.code.validity', ['minutes' => $this->validMinutes]))
            ->line(__('auth::messages.code.ignore'));
    }
}
