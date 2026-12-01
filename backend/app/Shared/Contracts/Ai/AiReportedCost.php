<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use InvalidArgumentException;

/** Exact provider-reported currency amount, not a user tariff or an estimated invoice. */
final readonly class AiReportedCost
{
    public string $amount;

    public function __construct(string $amount, public string $currency)
    {
        if (! preg_match('/^(?:0|[1-9][0-9]{0,23})(?:\.[0-9]{1,24})?$/D', $amount) || ! preg_match('/^[A-Z]{3}$/D', $currency)) {
            throw new InvalidArgumentException('Invalid provider-reported AI cost.');
        }
        $this->amount = str_contains($amount, '.') ? rtrim(rtrim($amount, '0'), '.') : $amount;
    }
}
