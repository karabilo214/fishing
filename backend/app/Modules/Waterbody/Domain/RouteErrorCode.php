<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Domain;

use App\Shared\Exceptions\ApiException;

/** Error codes of routes to a waterbody (see docs/API_CONTRACTS.md). */
enum RouteErrorCode: string
{
    case NotConfigured = 'route_not_configured';
    case ProviderUnavailable = 'route_provider_unavailable';

    public function exception(): ApiException
    {
        [$status, $title] = match ($this) {
            self::NotConfigured => [503, 'No routing provider is configured'],
            self::ProviderUnavailable => [503, 'Routing provider is temporarily unavailable'],
        };

        return new ApiException($this->value, $status, $title);
    }
}
