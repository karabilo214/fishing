<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Bootstrap;

use App\Shared\Contracts\Bootstrap\BootstrapSection;
use Carbon\CarbonImmutable;

/**
 * Server time lets the app detect a wrong device clock (forecast freshness, token expiry).
 */
final readonly class ServerSection implements BootstrapSection
{
    public function key(): string
    {
        return 'server';
    }

    public function data(string $userId): array
    {
        return [
            'time' => CarbonImmutable::now('UTC')->format(DATE_ATOM),
            'api_version' => 'v1',
        ];
    }
}
