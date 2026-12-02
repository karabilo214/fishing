<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Infrastructure\Proxy;

use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Http\Client\Factory;
use JsonException;
use Throwable;

/** One operator-configured authority hop. Never forwards account headers or vendor credentials. */
final readonly class GeoAuthority
{
    public function __construct(private Factory $http, private ?string $baseUrl, private ?string $applicationUrl) {}

    /** @param array<string,mixed> $input
     * @return array<string,mixed>
     */
    public function post(string $path, array $input): array
    {
        $parts = is_string($this->baseUrl) ? parse_url($this->baseUrl) : false;
        $own = is_string($this->applicationUrl) ? parse_url($this->applicationUrl) : false;
        if (! is_array($parts) || ($parts['scheme'] ?? null) !== 'https' || ! isset($parts['host'])
            || isset($parts['user']) || isset($parts['pass']) || isset($parts['query']) || isset($parts['fragment'])
            || ! in_array($parts['path'] ?? '', ['', '/'], true)
            || (is_array($own) && strtolower($own['host'] ?? '') === strtolower($parts['host']) && ($own['port'] ?? 443) === ($parts['port'] ?? 443))) {
            throw self::unavailable();
        }
        try {
            $response = $this->http->timeout(30)->withoutRedirecting()->withOptions(['verify' => true, 'debug' => false])
                ->withHeaders(['X-FishTactix-Geo-Hop' => '1', 'Accept' => 'application/json'])
                ->post(rtrim((string) $this->baseUrl, '/') . '/api/v1/' . $path, $input);
        } catch (Throwable) {
            throw self::unavailable();
        }
        if (! $response->successful()) {
            throw self::unavailable();
        }
        try {
            $data = json_decode($response->body(), true, flags: JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            throw self::unavailable();
        }
        if (! is_array($data) || ! is_array($data['data'] ?? null)) {
            throw self::unavailable();
        }
        /** @var array<string,mixed> $payload */
        $payload = $data['data'];

        return $payload;
    }

    public static function unavailable(): ApiException
    {
        return ApiException::of(ErrorCode::GeoAuthorityUnavailable);
    }
}
