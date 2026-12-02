<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Infrastructure\Proxy;

use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Recommendation\IanaTimezone;
use App\Shared\Contracts\TripPlanning\TripPlace;
use App\Shared\Contracts\TripPlanning\TripPlaces;

final readonly class ProxyTripPlaces implements TripPlaces
{
    public function __construct(private GeoAuthority $authority) {}

    public function search(string $text, ?string $language = null): array
    {
        return $this->parse($this->authority->post('trips/places/search', ['text' => $text, 'language' => $language]), 'search');
    }

    public function resolve(GeoPoint $point, ?string $language = null): array
    {
        return $this->parse($this->authority->post('trips/places/resolve', ['latitude' => $point->latitude, 'longitude' => $point->longitude, 'language' => $language]), 'map', $point);
    }

    /** @param array<string,mixed> $payload
     * @return list<TripPlace>
     */
    private function parse(array $payload, string $selection, ?GeoPoint $requested = null): array
    {
        $rows = $payload['places'] ?? null;
        if (! is_array($rows) || ! array_is_list($rows) || ($requested !== null && count($rows) > 1)) {
            throw GeoAuthority::unavailable();
        }
        $places = [];
        foreach ($rows as $row) {
            $point = is_array($row) && is_array($row['point'] ?? null) ? $row['point'] : [];
            $lat = $point['latitude'] ?? null;
            $lon = $point['longitude'] ?? null;
            if (! (is_float($lat) || is_int($lat)) || ! (is_float($lon) || is_int($lon)) || ! is_finite((float) $lat) || ! is_finite((float) $lon) || abs((float) $lat) > 90 || abs((float) $lon) > 180
                || ! is_array($row) || ($row['source_id'] ?? null) !== 'geoapify-geocoding-v1' || ($row['selection'] ?? null) !== $selection
                || ! is_string($row['attribution'] ?? null) || trim($row['attribution']) === '') {
                throw GeoAuthority::unavailable();
            }
            foreach (['label', 'timezone_id', 'source_record_id', 'label_kind'] as $field) {
                if (! array_key_exists($field, $row) || ($row[$field] !== null && ! is_string($row[$field]))) {
                    throw GeoAuthority::unavailable();
                }
            }
            $zone = $row['timezone_id'];
            if (($zone !== null && IanaTimezone::resolve($zone) === null) || ! in_array($row['label_kind'], [null, 'place_name', 'nearby_address'], true)
                || ($requested !== null && ((float) $lat !== $requested->latitude || (float) $lon !== $requested->longitude))) {
                throw GeoAuthority::unavailable();
            }
            $places[] = new TripPlace(new GeoPoint((float) $lat, (float) $lon), $row['label'], $zone, $row['source_id'], $row['source_record_id'], $row['attribution'], $selection, $row['label_kind']);
        }

        return $places;
    }
}
