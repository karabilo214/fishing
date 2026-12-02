<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/** A local admission guard refused the call before any external HTTP request. */
final class ProviderCallLimited extends ProviderUnavailable
{
    public function __construct(public readonly ProviderLimitReason $reason)
    {
        parent::__construct('External provider call was limited locally.');
    }
}
