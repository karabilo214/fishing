<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application;

use App\Modules\Auth\Domain\Enums\CodePurpose;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\Auth\Infrastructure\Notifications\OneTimeCodeNotification;
use Illuminate\Contracts\Config\Repository as Config;

final readonly class CodeSender
{
    public function __construct(
        private OneTimeCodes $codes,
        private Config $config,
    ) {}

    public function send(User $user, CodePurpose $purpose): void
    {
        $code = $this->codes->issue($user, $purpose);
        $ttl = $this->config->get('auth.mobile.code_ttl_minutes');

        $user->notify(new OneTimeCodeNotification($code, $purpose, is_int($ttl) ? $ttl : 15));
    }
}
