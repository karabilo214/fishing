<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use App\Shared\Exceptions\ApiException;

/** Error codes of the Weather module (see docs/API_CONTRACTS.md). */
enum WeatherErrorCode: string
{
    case NotConfigured = 'weather_not_configured';
    case ProviderUnavailable = 'weather_provider_unavailable';

    public function exception(?string $detail = null): ApiException
    {
        [$status, $title] = match ($this) {
            self::NotConfigured => [503, 'No weather provider is configured'],
            self::ProviderUnavailable => [503, 'Weather provider is temporarily unavailable'],
        };

        return new ApiException($this->value, $status, $title, $detail);
    }
}
