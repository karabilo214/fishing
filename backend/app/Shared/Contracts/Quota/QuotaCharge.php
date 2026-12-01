<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Quota;

use InvalidArgumentException;

/** Integer request units, never currency or a cost supplied by an HTTP client. */
final readonly class QuotaCharge
{
    public function __construct(public string $resource, public int $units)
    {
        if (preg_match('/^[a-z][a-z0-9_.-]{0,63}$/D', $resource) !== 1 || $units < 1 || $units > 2_147_483_647) {
            throw new InvalidArgumentException('Invalid quota charge.');
        }
    }
}
