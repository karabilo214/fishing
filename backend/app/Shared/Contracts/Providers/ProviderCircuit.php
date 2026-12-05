<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

interface ProviderCircuit
{
    /** An open circuit refuses I/O. After cooldown only one probe may proceed. */
    public function allows(string $provider): bool;

    public function isOpen(string $provider): bool;

    public function success(string $provider): void;

    public function failure(string $provider): void;
}
