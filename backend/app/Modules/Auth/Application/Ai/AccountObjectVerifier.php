<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application\Ai;

use App\Modules\Auth\Domain\Models\User;
use App\Shared\Contracts\Ai\AiObjectKind;
use App\Shared\Contracts\Ai\AiObjectVerifier;

final readonly class AccountObjectVerifier implements AiObjectVerifier
{
    public function kind(): AiObjectKind
    {
        return AiObjectKind::Account;
    }

    public function allows(string $ownerId, string $id, ?string $waterbodyId, ?string $sha256): bool
    {
        return $ownerId === $id && User::query()->whereKey($ownerId)->whereNotNull('email_verified_at')->whereNull('blocked_at')
            ->whereNull('deletion_requested_at')->whereNull('deletion_scheduled_for')->exists();
    }
}
