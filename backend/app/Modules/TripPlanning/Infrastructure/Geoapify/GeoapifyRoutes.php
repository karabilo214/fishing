<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Infrastructure\Geoapify;

use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderCallLimited;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use App\Shared\Contracts\Providers\Route;
use App\Shared\Contracts\Providers\RoutingProvider;
use App\Shared\Contracts\Providers\TravelMode;
use Illuminate\Http\Client\Factory;
use JsonException;
use Throwable;

/** Planning geometry and road estimate from one answer; no turn-by-turn or access permission claim. */
final readonly class GeoapifyRoutes implements RoutingProvider
{
    public const string ID = 'geoapify-routing-v1';

    public function __construct(private Factory $http, private GeoapifyFreeBudget $budget, private ?string $key) {}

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
        if (! $this->enabled() || $mode !== TravelMode::Driving) {
            throw new ProviderUnavailable('Geoapify routing is unavailable.');
        }
        $token = $this->budget->reserveRouting();
        $credits = null;
        try {
            try {
                $response = $this->http->timeout(min(10.0, max(0.1, $timeoutSeconds)))->withoutRedirecting()
                    ->withOptions(['verify' => true, 'debug' => false])->withHeaders(['x-api-key' => (string) $this->key])
                    ->get('https://api.geoapify.com/v1/routing', ['waypoints' => $from->latitude . ',' . $from->longitude . '|' . $to->latitude . ',' . $to->longitude,
                        'mode' => 'drive', 'traffic' => 'free_flow', 'units' => 'metric', 'format' => 'geojson', 'details' => 'route_details']);
            } catch (Throwable) {
                throw new ProviderUnavailable('Geoapify routing connection failed.');
            }
            if (! $response->successful()) {
                throw new ProviderUnavailable('Geoapify routing request failed.');
            }
            if (strlen($response->body()) > 8 * 1024 * 1024) {
                throw new ProviderUnavailable('Geoapify routing response exceeds the technical byte limit.');
            }
            try {
                $data = json_decode($response->body(), true, flags: JSON_THROW_ON_ERROR);
            } catch (JsonException) {
                throw new ProviderUnavailable('Geoapify routing returned invalid JSON.');
            }
            if (! is_array($data) || ($data['type'] ?? null) !== 'FeatureCollection' || ! is_array($data['features'] ?? null) || ! array_is_list($data['features'])) {
                throw new ProviderUnavailable('Geoapify routing returned invalid data.');
            }
            if ($data['features'] === []) {
                return null;
            }
            if (count($data['features']) !== 1) {
                throw new ProviderUnavailable('Geoapify routing returned ambiguous alternatives.');
            }
            $feature = $data['features'][0];
            if (! is_array($feature) || ($feature['type'] ?? null) !== 'Feature') {
                throw new ProviderUnavailable('Geoapify routing returned an invalid route feature.');
            }
            $properties = is_array($feature['properties'] ?? null) ? $feature['properties'] : [];
            if (($properties['distance_units'] ?? null) !== 'meters') {
                throw new ProviderUnavailable('Geoapify routing returned invalid measurement units.');
            }
            $distance = $properties['distance'] ?? null;
            $duration = $properties['time'] ?? null;
            if (! self::nonnegative($distance) || ! self::nonnegative($duration) || (float) $duration >= PHP_INT_MAX || (float) $distance / 500000 >= PHP_INT_MAX - 2) {
                throw new ProviderUnavailable('Geoapify routing returned invalid measurements.');
            }
            $geometry = self::geometry($feature['geometry'] ?? null);
            // Invalid geometry makes the answer unverifiable: retain the conservative full hold.
            if (($feature['geometry'] ?? null) !== null && $geometry === null) {
                throw new ProviderUnavailable('Geoapify routing returned invalid geometry.');
            }
            $impassable = false;
            foreach (is_array($properties['legs'] ?? null) ? $properties['legs'] : [] as $leg) {
                foreach (is_array($leg) && is_array($leg['steps'] ?? null) ? $leg['steps'] : [] as $step) {
                    if (is_array($step) && ($step['surface'] ?? null) === 'impassable') {
                        $impassable = true;
                    }
                }
            }
            $credits = 2 + (int) floor((float) $distance / 500000);

            return new Route(
                (float) $distance,
                (float) $duration,
                [],
                $impassable ? null : $geometry,
                $credits,
                $impassable ? 'known_impassable' : ($geometry === null ? 'missing_geometry' : null),
                $impassable,
            );
        } finally {
            // Unknown response/transport charge consumes the entire reserved remainder. No auto retry.
            try {
                $this->budget->settleRouting($token, $credits);
            } catch (ProviderCallLimited) {
                // HTTP already ran: keep the conservative hold and count a real failed attempt.
                throw new ProviderUnavailable('Geoapify routing accounting is unavailable.');
            }
        }
    }

    /** @phpstan-assert-if-true int|float $value */
    private static function nonnegative(mixed $value): bool
    {
        return (is_float($value) || is_int($value)) && is_finite((float) $value) && $value >= 0;
    }

    /** @return array{type:'MultiLineString',coordinates:list<list<array{float,float}>>}|null */
    public static function geometry(mixed $value): ?array
    {
        if (! is_array($value) || ($value['type'] ?? null) !== 'MultiLineString' || ! is_array($value['coordinates'] ?? null) || ! array_is_list($value['coordinates']) || $value['coordinates'] === []) {
            return null;
        }
        $lines = [];
        foreach ($value['coordinates'] as $line) {
            if (! is_array($line) || ! array_is_list($line) || count($line) < 2) {
                return null;
            }
            $points = [];
            foreach ($line as $point) {
                if (! is_array($point) || ! array_is_list($point) || count($point) !== 2
                    || ! (is_int($point[0]) || is_float($point[0])) || ! (is_int($point[1]) || is_float($point[1]))
                    || ! is_finite((float) $point[0]) || ! is_finite((float) $point[1]) || abs((float) $point[0]) > 180 || abs((float) $point[1]) > 90) {
                    return null;
                }
                $points[] = [(float) $point[0], (float) $point[1]];
            }
            $lines[] = $points;
        }

        return ['type' => 'MultiLineString', 'coordinates' => $lines];
    }
}
