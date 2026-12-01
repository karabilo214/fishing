<?php

declare(strict_types=1);

namespace App\Modules\Weather\Infrastructure;

use App\Modules\Weather\Domain\WeatherUnavailable;
use Illuminate\Contracts\Cache\Repository as Cache;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Factory as Http;

/**
 * GET of a feed with If-Modified-Since / If-None-Match: an unchanged feed costs a 304 and is
 * served from the last copy, so a large feed is not downloaded every few minutes.
 */
final readonly class ConditionalFeed
{
    private const int KEEP_SECONDS = 2 * 86400;

    public function __construct(private Http $http, private Cache $cache) {}

    /**
     * @param array<string, string> $headers
     * @param array<string, string> $query
     * @throws WeatherUnavailable
     */
    public function get(string $name, string $url, array $query, array $headers, float $timeoutSeconds): string
    {
        $key = 'weather:feed:' . $name;
        /** @var array{body: string, last_modified: string|null, etag: string|null}|null $cached */
        $cached = $this->cache->get($key);
        if ($cached !== null && $cached['last_modified'] !== null) {
            $headers['If-Modified-Since'] = $cached['last_modified'];
        }
        if ($cached !== null && $cached['etag'] !== null) {
            $headers['If-None-Match'] = $cached['etag'];
        }
        try {
            $response = $this->http->withHeaders($headers)->timeout($timeoutSeconds)->get($url, $query);
        } catch (ConnectionException $error) {
            throw new WeatherUnavailable("Feed {$name} request failed.", true, $error);
        }
        if ($response->status() === 304 && $cached !== null) {
            return $cached['body'];
        }
        if (! $response->successful()) {
            $retryable = $response->serverError() || $response->status() === 429;
            throw new WeatherUnavailable("Feed {$name} responded with status {$response->status()}.", $retryable);
        }
        $body = $response->body();
        $this->cache->put($key, [
            'body' => $body,
            'last_modified' => $response->header('Last-Modified') ?: null,
            'etag' => $response->header('ETag') ?: null,
        ], self::KEEP_SECONDS);

        return $body;
    }
}
