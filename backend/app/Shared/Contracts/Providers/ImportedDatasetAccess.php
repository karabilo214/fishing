<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/** Registry controls apply to local imported data as well as live provider calls. */
interface ImportedDatasetAccess
{
    public function allows(string $providerId): bool;
}
