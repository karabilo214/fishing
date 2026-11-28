<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application;

use App\Modules\Auth\Contracts\Accounts;
use App\Modules\Auth\Contracts\Data\AccountSummary;
use App\Modules\Auth\Domain\Models\User;
use InvalidArgumentException;

final readonly class AccountsService implements Accounts
{
    public function summary(string $userId): AccountSummary
    {
        $user = User::query()->findOrFail($userId);

        return new AccountSummary(
            id: $user->id,
            email: $user->email,
            emailVerified: $user->hasVerifiedEmail(),
            hasPassword: $user->password !== null,
            locale: $user->locale,
        );
    }

    public function setLocale(string $userId, string $locale): void
    {
        if (! in_array($locale, self::LOCALES, true)) {
            throw new InvalidArgumentException("Unsupported locale [{$locale}].");
        }

        User::query()->whereKey($userId)->update(['locale' => $locale]);
    }
}
