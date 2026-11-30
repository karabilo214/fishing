<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Google;

use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use App\Shared\Contracts\Providers\Route;
use App\Shared\Contracts\Providers\RoutingProvider;
use App\Shared\Contracts\Providers\TravelMode;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Factory as Http;

/**
 * Google Routes API, Compute Routes (ADR-0017).
 *
 * Only distance and duration are asked for (field mask), without traffic, which keeps the
 * request in the Essentials tier. The server key is restricted to the server's IP address.
 */
final readonly class GoogleRoutes implements RoutingProvider
{
    public const string ID = 'google-routes-v2';

    private const string URL = 'https://routes.googleapis.com/directions/v2:computeRoutes';

    public function __construct(private Http $http, private ?string $key) {}

    public function id(): string
    {
        return self::ID;
    }

    public function enabled(): bool
    {
        return $this->key !== null && trim($this->key) !== '';
    }

    public function route(GeoPoint $from, GeoPoint $to, TravelMode $mode, float $timeoutSeconds = 10.0): ?Route
    {
        if (! $this->enabled()) {
            throw new ProviderUnavailable('Google Routes is not configured.');
        }
        $body = [
            'origin' => ['location' => ['latLng' => ['latitude' => $from->latitude, 'longitude' => $from->longitude]]],
            'destination' => ['location' => ['latLng' => ['latitude' => $to->latitude, 'longitude' => $to->longitude]]],
            'travelMode' => match ($mode) {
                TravelMode::Driving => 'DRIVE',
                TravelMode::Walking => 'WALK',
                TravelMode::Cycling => 'BICYCLE',
            },
        ];
        if ($mode === TravelMode::Driving) {
            // Without traffic: cheaper and enough for "how far is it".
            $body['routingPreference'] = 'TRAFFIC_UNAWARE';
        }
        try {
            $response = $this->http
                ->timeout($timeoutSeconds)
                ->withHeaders([
                    'X-Goog-Api-Key' => (string) $this->key,
                    'X-Goog-FieldMask' => 'routes.distanceMeters,routes.duration',
                ])
                ->post(self::URL, $body);
        } catch (ConnectionException $error) {
            throw new ProviderUnavailable('Google Routes connection failed.', true, $error);
        }
        if (! $response->successful()) {
            $status = $response->status();
            throw new ProviderUnavailable("Google Routes answered {$status}.", $status === 429 || $status >= 500);
        }
        $route = $response->json('routes.0');
        if (! is_array($route)) {
            return null;
        }
        $distance = $route['distanceMeters'] ?? 0;
        $duration = $route['duration'] ?? null;
        if (! is_numeric($distance) || ! is_string($duration) || preg_match('/^(\d+(?:\.\d+)?)s$/D', $duration, $m) !== 1) {
            throw new ProviderUnavailable('Google Routes answered without a duration.');
        }

        return new Route((float) $distance, (float) $m[1], []);
    }
}
