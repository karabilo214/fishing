<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Application;

use App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyPlaces;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Providers\ProviderDefinition;
use App\Shared\Contracts\Providers\ProviderKind;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use App\Shared\Contracts\TripPlanning\TripPlace;
use App\Shared\Contracts\TripPlanning\TripPlaces;
use App\Shared\Exceptions\ApiException;

final readonly class GeoapifyTripPlaces implements TripPlaces
{
    public function __construct(private GeoapifyPlaces $adapter, private ProviderCalls $calls) {}

    public function search(string $text, ?string $language = null): array
    {
        $this->configured();
        try {
            // Search has no user coordinate. The registered source has worldwide coverage.
            return $this->calls->call(
                ProviderKind::Geocoding,
                new GeoPoint(0, 0),
                'search',
                fn(ProviderDefinition $p): array => $this->adapter->search($text, $language, $p->timeoutSeconds),
                [GeoapifyPlaces::ID],
            )->value;
        } catch (ProviderUnavailable) {
            throw self::unavailable();
        }
    }

    public function resolve(GeoPoint $point, ?string $language = null): array
    {
        $this->configured();
        $metadata = ['label' => null, 'record_id' => null, 'attribution' => GeoapifyPlaces::ATTRIBUTION];
        $delivered = false;
        try {
            $metadata = $this->calls->call(
                ProviderKind::Geocoding,
                $point,
                'reverse',
                fn(ProviderDefinition $p): array => $this->adapter->reverse($point, $language, $p->timeoutSeconds),
                [GeoapifyPlaces::ID],
            )->value;
            $delivered = true;
        } catch (ProviderUnavailable) {
            // Address metadata is optional; a timezone may still be available for the exact point.
        }
        $zone = null;
        try {
            $zone = $this->calls->call(
                ProviderKind::Geocoding,
                $point,
                'timezone',
                fn(ProviderDefinition $p): ?string => $this->adapter->timezone($point, $p->timeoutSeconds),
                [GeoapifyPlaces::ID],
            )->value;
            $delivered = true;
        } catch (ProviderUnavailable) {
            // Never copy the nearby address's timezone onto a different selected point.
        }
        if (! $delivered) {
            throw self::unavailable();
        }

        return [new TripPlace($point, $metadata['label'], $zone, GeoapifyPlaces::ID, $metadata['record_id'], $metadata['attribution'], 'map', $metadata['label'] === null ? null : 'nearby_address')];
    }

    private function configured(): void
    {
        if (! $this->adapter->enabled()) {
            throw self::unavailable();
        }
    }

    private static function unavailable(): ApiException
    {
        return new ApiException('place_lookup_unavailable', 503, 'Place lookup is unavailable');
    }
}
