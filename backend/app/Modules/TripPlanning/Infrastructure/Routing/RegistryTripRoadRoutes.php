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
        $key = hash('sha256', json_encode([$origin->latitude, $origin->longitude, $destination->latitude, $destination->longitude, 'driving'], JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION));

        return $this->cache->remember('routing', 'trip:geoapify-routing-v1:geometry-v1:' . $key, fn(): array => $this->fetch($origin, $destination));
    }

    /** @return array{status:'available'|'no_route'|'unavailable',duration_seconds:int|null,distance_m:float|null,provider:string|null,attribution:string|null,fetched_at:string,geometry?:array{type:'MultiLineString',coordinates:list<list<array{float,float}>>}|null,geometry_status?:'available'|'unavailable',geometry_reason?:string|null,usage?:array{credits:int|null,budget_policy:'soft_actual_cost'|'proxy',charge_status:'settled'|'conservative'|'unknown'}} */
    private function fetch(GeoPoint $origin, GeoPoint $destination): array
    {
        $base = ['status' => 'unavailable', 'duration_seconds' => null, 'distance_m' => null, 'provider' => null,
            'geometry' => null, 'geometry_status' => 'unavailable', 'geometry_reason' => 'source_unavailable',
            'usage' => ['credits' => null, 'budget_policy' => 'soft_actual_cost', 'charge_status' => 'unknown'],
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
        $from = $origin;
        $to = $destination;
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
                $base['geometry_reason'] = 'no_route';
                $base['usage']['charge_status'] = 'conservative';
            } elseif ($route->impassable) {
                $base['geometry_reason'] = 'known_impassable';
                $base['usage'] = ['credits' => $route->credits, 'budget_policy' => 'soft_actual_cost', 'charge_status' => 'settled'];
            } elseif (is_finite($route->durationS) && is_finite($route->distanceM) && $route->durationS >= 0 && $route->distanceM >= 0 && $route->durationS < PHP_INT_MAX) {
                $base['status'] = 'available';
                $base['duration_seconds'] = (int) ceil($route->durationS);
                $base['distance_m'] = $route->distanceM;
                $base['geometry'] = $route->geometry;
                $base['geometry_status'] = $route->geometry === null ? 'unavailable' : 'available';
                $base['geometry_reason'] = $route->geometryReason;
                $base['usage'] = ['credits' => $route->credits, 'budget_policy' => 'soft_actual_cost', 'charge_status' => $route->credits === null ? 'unknown' : 'settled'];
            }
        } catch (ProviderUnavailable) {
            // A draft remains usable when routing cannot deliver facts.
        }

        return $base;
    }
}
