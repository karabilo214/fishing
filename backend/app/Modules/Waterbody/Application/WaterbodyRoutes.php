<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Modules\Waterbody\Domain\RouteErrorCode;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderCache;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Providers\ProviderDefinition;
use App\Shared\Contracts\Providers\ProviderKind;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use App\Shared\Contracts\Providers\RoutingProvider;
use App\Shared\Contracts\Providers\TravelMode;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/**
 * Travel to a waterbody from the user's approximate position (roadmap 2.4.3, ADR-0017).
 *
 * The destination is the shore point nearest to the start, not the centre: a big lake's
 * centre is far from any road. The start is rounded to 0.01° (~1 km) before it reaches the
 * provider or the cache, and it is never logged.
 */
final readonly class WaterbodyRoutes
{
    /** @param list<RoutingProvider> $providers */
    public function __construct(
        private ConnectionInterface $db,
        private array $providers,
        private ProviderCalls $calls,
        private ProviderCache $cache,
    ) {}

    /**
     * Null for an unknown waterbody.
     *
     * @return array{route: array{distance_m: float, duration_s: float}|null, provider: string|null, attribution: string|null}|null
     */
    public function route(string $waterbodyId, float $latitude, float $longitude, TravelMode $mode, ?float $targetLatitude = null, ?float $targetLongitude = null): ?array
    {
        $lat = round($latitude, 2);
        $lon = round($longitude, 2);
        $selected = $targetLatitude !== null && $targetLongitude !== null;
        $shore = $this->db->selectOne(
            'SELECT ST_Y(p) AS lat, ST_X(p) AS lon,
                CASE WHEN ? = 1 THEN false ELSE ST_Intersects(COALESCE(w.geom,w.river_centerline), s.point) END AS inside
             FROM waterbodies w
             CROSS JOIN LATERAL (SELECT ST_SetSRID(ST_MakePoint(?, ?), 4326) AS point) s
             CROSS JOIN LATERAL (SELECT ST_SetSRID(ST_MakePoint(?, ?), 4326) AS point) q
             CROSS JOIN LATERAL (SELECT ST_ClosestPoint(CASE WHEN w.geom IS NULL THEN w.river_centerline ELSE ST_Boundary(w.geom) END, q.point) AS p) c
             WHERE w.id = ? AND (? = 0 OR (w.kind = \'river\' AND ST_DWithin(
                COALESCE(w.geom,w.river_centerline)::geography,q.point::geography,300)))',
            [$selected ? 1 : 0, $lon, $lat, $targetLongitude ?? $lon, $targetLatitude ?? $lat, $waterbodyId, $selected ? 1 : 0],
        );
        if (! $shore instanceof stdClass || ! is_numeric($shore->lat) || ! is_numeric($shore->lon)) {
            return null;
        }
        if ($shore->inside === true) {
            // Already there: nothing to ask a paid provider.
            return ['route' => ['distance_m' => 0.0, 'duration_s' => 0.0], 'provider' => null, 'attribution' => null];
        }
        $adapters = [];
        foreach ($this->providers as $provider) {
            if ($provider->enabled()) {
                $adapters[$provider->id()] = $provider;
            }
        }
        if ($adapters === []) {
            throw RouteErrorCode::NotConfigured->exception();
        }
        $from = new GeoPoint($lat, $lon);
        $to = new GeoPoint(round((float) $shore->lat, 5), round((float) $shore->lon, 5));
        $key = implode(':', [$waterbodyId, $lat, $lon, $mode->value, $to->latitude, $to->longitude]);
        try {
            /** @var array{route: array{distance_m: float, duration_s: float}|null, provider: string|null, attribution: string|null} */
            return $this->cache->remember('routing', $key, function () use ($adapters, $from, $to, $mode): array {
                $result = $this->calls->call(
                    ProviderKind::Routing,
                    $from,
                    'route',
                    static fn(ProviderDefinition $p) => $adapters[$p->id]->route($from, $to, $mode, $p->timeoutSeconds),
                    array_keys($adapters),
                );
                $route = $result->value;

                return [
                    'route' => $route === null ? null : ['distance_m' => $route->distanceM, 'duration_s' => $route->durationS],
                    'provider' => $result->provider->id,
                    'attribution' => $result->provider->attribution,
                ];
            });
        } catch (ProviderUnavailable) {
            throw RouteErrorCode::ProviderUnavailable->exception();
        }
    }
}
