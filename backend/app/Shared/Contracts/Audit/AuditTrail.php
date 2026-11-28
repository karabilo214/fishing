<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Audit;

/**
 * Append-only audit log (spec §28, §29): administrator actions, access to private data,
 * security-relevant events. Never stores secrets, passwords, tokens or payment details.
 */
interface AuditTrail
{
    /**
     * @param  string  $action  dot-notation verb, e.g. "admin.user.blocked", "privacy.data.accessed"
     * @param  array<string, mixed>  $context  minimal non-sensitive details (reason, changed fields)
     */
    public function record(
        string $action,
        ?string $subjectType = null,
        ?string $subjectId = null,
        array $context = [],
    ): void;
}
