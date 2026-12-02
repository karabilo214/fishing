<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Infrastructure\Geoapify;

use App\Shared\Contracts\Providers\DataProvider;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use App\Shared\Contracts\Recommendation\IanaTimezone;
use App\Shared\Contracts\TripPlanning\TripPlace;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Factory;
use JsonException;

/** Geoapify free-only explicit geocoding, never autocomplete or offset-based timezone guessing. */
final readonly class GeoapifyPlaces implements DataProvider
{
    public const string ID = 'geoapify-geocoding-v1';
    public const string ATTRIBUTION = 'Powered by Geoapify (https://www.geoapify.com/); © OpenStreetMap contributors (https://www.openstreetmap.org/copyright)';

    public function __construct(private Factory $http, private GeoapifyFreeBudget $budget, private ?string $key) {}

    public function id(): string
    {
        return self::ID;
    }

    public function enabled(): bool
    {
        return $this->key !== null && trim($this->key) !== '';
    }

    /** @return list<TripPlace> */
    public function search(string $text, ?string $language, float $timeout): array
    {
        $data = $this->request('geocode/search', ['text' => $text, 'format' => 'json'] + ($language === null ? [] : ['lang' => $language]), $timeout);
        $rows = $data['results'] ?? null;
        if (! is_array($rows) || ! array_is_list($rows)) {
            throw new ProviderUnavailable('Geoapify returned invalid geocoding data.');
        }
        $places = [];
        foreach ($rows as $row) {
            if (! is_array($row)) {
                throw new ProviderUnavailable('Geoapify returned invalid place data.');
            }
            $lat = $row['lat'] ?? null;
            $lon = $row['lon'] ?? null;
            if (! self::number($lat) || ! self::number($lon) || abs((float) $lat) > 90 || abs((float) $lon) > 180) {
                throw new ProviderUnavailable('Geoapify returned invalid coordinates.');
            }
            $zone = is_array($row['timezone'] ?? null) ? $row['timezone']['name'] ?? null : null;
            $places[] = new TripPlace(
                new GeoPoint((float) $lat, (float) $lon),
                self::string($row['formatted'] ?? null),
                self::zone($zone),
                self::ID,
                self::string($row['place_id'] ?? null),
                self::attribution($row),
                'search',
                'place_name',
            );
        }

        return $places;
    }

    /** @return array{label:string|null,record_id:string|null,attribution:string} */
    public function reverse(GeoPoint $point, ?string $language, float $timeout): array
    {
        $data = $this->request('geocode/reverse', ['lat' => $point->latitude, 'lon' => $point->longitude, 'format' => 'json'] + ($language === null ? [] : ['lang' => $language]), $timeout);
        $rows = $data['results'] ?? null;
        if (! is_array($rows) || ! array_is_list($rows)) {
            throw new ProviderUnavailable('Geoapify returned invalid reverse data.');
        }
        $row = $rows[0] ?? [];
        if (! is_array($row)) {
            throw new ProviderUnavailable('Geoapify returned invalid reverse place.');
        }

        return ['label' => self::string($row['formatted'] ?? null), 'record_id' => self::string($row['place_id'] ?? null), 'attribution' => self::attribution($row)];
    }

    public function timezone(GeoPoint $point, float $timeout): ?string
    {
        $data = $this->request('timezone', ['lat' => $point->latitude, 'lon' => $point->longitude], $timeout);
        // Never attach a response for another point, or select one side of a disputed boundary.
        if (! self::number($data['lat'] ?? null) || ! self::number($data['lon'] ?? null)
            || (float) $data['lat'] !== $point->latitude || (float) $data['lon'] !== $point->longitude) {
            throw new ProviderUnavailable('Geoapify returned mismatched timezone coordinates.');
        }
        $zones = $data['timezones'] ?? null;
        if (! is_array($zones) || ! array_is_list($zones)) {
            throw new ProviderUnavailable('Geoapify returned invalid timezone data.');
        }

        return count($zones) === 1 && is_array($zones[0]) ? self::zone($zones[0]['name'] ?? null) : null;
    }

    /** @param array<string,string|float> $parameters
     * @return array<string,mixed>
     */
    private function request(string $path, array $parameters, float $timeout): array
    {
        if (! $this->enabled()) {
            throw new ProviderUnavailable('Geoapify is not configured.');
        }
        $this->budget->reserve();
        try {
            $response = $this->http->timeout(min(10.0, max(0.1, $timeout)))->withoutRedirecting()->withOptions(['verify' => true, 'debug' => false])->withHeaders(['x-api-key' => (string) $this->key])->get('https://api.geoapify.com/v1/' . $path, $parameters);
        } catch (ConnectionException) {
            // Do not retain the original exception: its URL can carry private search text/coordinates.
            throw new ProviderUnavailable('Geoapify connection failed.', true);
        }
        if (! $response->successful()) {
            throw new ProviderUnavailable('Geoapify request failed.', $response->status() >= 500);
        }
        try {
            $decoded = json_decode($response->body(), true, flags: JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            throw new ProviderUnavailable('Geoapify returned invalid JSON.');
        }
        if (! is_array($decoded) || array_is_list($decoded)) {
            throw new ProviderUnavailable('Geoapify returned invalid response.');
        }

        /** @var array<string,mixed> $decoded */
        return $decoded;
    }

    /** @phpstan-assert-if-true int|float $value */
    private static function number(mixed $value): bool
    {
        return (is_float($value) || is_int($value)) && is_finite((float) $value);
    }

    private static function string(mixed $value): ?string
    {
        return is_string($value) && trim($value) !== '' ? $value : null;
    }

    private static function zone(mixed $value): ?string
    {
        return is_string($value) && IanaTimezone::resolve($value) !== null ? $value : null;
    }

    /** @param array<array-key,mixed> $row */
    private static function attribution(array $row): string
    {
        $source = is_array($row['datasource'] ?? null) ? self::string($row['datasource']['attribution'] ?? null) : null;

        return self::ATTRIBUTION . ($source === null ? '' : '; ' . $source);
    }
}
