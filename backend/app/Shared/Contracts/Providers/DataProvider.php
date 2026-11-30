<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/**
 * An adapter of one external provider. Its id matches `data_providers.id`; the registry,
 * not the adapter, decides whether and in which order it is used.
 */
interface DataProvider
{
    public function id(): string;
}
