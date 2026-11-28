<?php

declare(strict_types=1);

namespace App\Modules\Auth\Contracts;

use App\Modules\Auth\Contracts\Data\AccountPage;
use App\Modules\Auth\Contracts\Data\AccountSummary;

/**
 * Public API of the Auth module for other modules. Accounts are referenced by their UUID only.
 */
interface Accounts
{
    /** Interface languages of V1 (spec §30). */
    public const array LOCALES = ['en', 'de', 'ru', 'uk'];

    public function summary(string $userId): AccountSummary;

    /**
     * Language used for e-mails and server-generated texts.
     */
    public function setLocale(string $userId, string $locale): void;

    /**
     * Admin search by email fragment or exact id, newest first.
     */
    public function search(?string $query, ?string $cursor, int $limit): AccountPage;

    /**
     * Blocks the account and signs it out on all devices.
     */
    public function block(string $userId): void;

    public function unblock(string $userId): void;
}
