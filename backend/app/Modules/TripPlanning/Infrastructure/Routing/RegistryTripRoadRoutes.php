<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Infrastructure\Routing;

use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderCache;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Providers\ProviderDefinition;
use App\Shared\Contracts\Providers\ProviderKind;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use App\Shared\Contracts\Providers\RoutingProvider;
use App\Shared\Contracts\Providers\TravelMode;
use App\Shared\Contracts\TripPlanning\TripRoadRoutes;
use App\Shared\Contracts\Weather\ForecastWindowRequest;
use Carbon\CarbonImmutable;

final readonly class RegistryTripRoadRoutes implements TripRoadRoutes
{
    /** @param list<RoutingProvider> $providers */
    public function __construct(private array $providers, private ProviderCalls $calls, private ProviderCache $cache) {}

    public function estimate(GeoPoint $origin, GeoPoint $destination): array
    {
        $key = hash('sha256', implode(':', [round($origin->latitude, 2), round($origin->longitude, 2), round($destination->latitude, 5), round($destination->longitude, 5), 'driving']));

        return $this->cache->remember('routing', 'trip:' . $key, fn(): array => $this->fetch($origin, $destination));
    }

    /** @return array{status:'available'|'no_route'|'unavailable',duration_seconds:int|null,distance_m:float|null,provider:string|null,attribution:string|null,fetched_at:string} */
    private function fetch(GeoPoint $origin, GeoPoint $destination): array
    {
        $base = ['status' => 'unavailable', 'duration_seconds' => null, 'distance_m' => null, 'provider' => null,
            'attribution' => null, 'fetched_at' => ForecastWindowRequest::utc(CarbonImmutable::now()->toDateTimeImmutable())];
        $adapters = [];
        foreach ($this->providers as $provider) {
            if ($provider->enabled()) {
                $adapters[$provider->id()] = $provider;
            }
        }
        if ($adapters === []) {
            return $base;
        }
        $from = new GeoPoint(round($origin->latitude, 2), round($origin->longitude, 2));
        $to = new GeoPoint(round($destination->latitude, 5), round($destination->longitude, 5));
        try {
            $result = $this->calls->call(
                ProviderKind::Routing,
                $from,
                'route',
                static fn(ProviderDefinition $p) => $adapters[$p->id]->route($from, $to, TravelMode::Driving, $p->timeoutSeconds),
                array_keys($adapters),
            );
            $route = $result->value;
            $base['provider'] = $result->provider->id;
            $base['attribution'] = $result->provider->attribution;
            if ($route === null) {
                $base['status'] = 'no_route';
            } elseif (is_finite($route->durationS) && is_finite($route->distanceM) && $route->durationS >= 0 && $route->distanceM >= 0 && $route->durationS < PHP_INT_MAX) {
                $base['status'] = 'available';
                $base['duration_seconds'] = (int) ceil($route->durationS);
                $base['distance_m'] = $route->distanceM;
            }
        } catch (ProviderUnavailable) {
            // A draft remains usable when routing cannot deliver facts.
        }

        return $base;
    }
}
