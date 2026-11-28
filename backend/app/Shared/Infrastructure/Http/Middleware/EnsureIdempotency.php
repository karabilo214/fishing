<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Http\Middleware;

use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use App\Shared\Security\ActorKey;
use Closure;
use Illuminate\Cache\CacheManager;
use Illuminate\Contracts\Cache\LockProvider;
use Illuminate\Contracts\Cache\Repository as Cache;
use Illuminate\Contracts\Config\Repository as Config;
use Illuminate\Http\Request;
use LogicException;
use Symfony\Component\HttpFoundation\Response;

/**
 * Makes unsafe requests safe to retry (Idempotency-Key header, spec §24, §27).
 *
 * Usage: ->middleware('idempotent') or ->middleware('idempotent:required').
 *
 *  - First request with a key: processed normally; the response (status < 500) is stored.
 *  - Repeated request with the same key and payload: the stored response is replayed
 *    with the "Idempotent-Replayed: true" header, the action is not executed again.
 *  - Same key with a different payload: 422 idempotency_key_reused.
 *  - Same key while the first request is still running: 409 idempotency_key_in_flight.
 *  - 5xx responses are not stored, so the client may retry with the same key.
 *
 * Keys are scoped per user (or per IP for guests), so different users never collide.
 */
final readonly class EnsureIdempotency
{
    public const string HEADER = 'Idempotency-Key';

    public const string REPLAYED_HEADER = 'Idempotent-Replayed';

    private const string KEY_FORMAT = '/^[A-Za-z0-9._:-]{8,255}$/';

    private const array UNSAFE_METHODS = ['POST', 'PUT', 'PATCH', 'DELETE'];

    /** Response headers that are part of the stored result. */
    private const array REPLAYED_HEADERS = ['content-type', 'location'];

    private Cache $cache;

    private LockProvider $locks;

    public function __construct(CacheManager $cache, private Config $config)
    {
        $name = $config->get('api.idempotency.store');
        $this->cache = $cache->store(is_string($name) && $name !== '' ? $name : null);

        $store = $this->cache->getStore();

        // Without atomic locks concurrent duplicates would both execute: fail fast instead.
        if (! $store instanceof LockProvider) {
            throw new LogicException('The idempotency cache store must support atomic locks.');
        }

        $this->locks = $store;
    }

    /**
     * @param  Closure(Request): Response  $next
     */
    public function handle(Request $request, Closure $next, string $mode = 'optional'): Response
    {
        if (! in_array($request->getMethod(), self::UNSAFE_METHODS, true)) {
            return $next($request);
        }

        $key = $request->headers->get(self::HEADER);

        if ($key === null) {
            if ($mode === 'required') {
                throw ApiException::of(ErrorCode::IdempotencyKeyRequired);
            }

            return $next($request);
        }

        if (preg_match(self::KEY_FORMAT, $key) !== 1) {
            throw ApiException::of(ErrorCode::IdempotencyKeyInvalid);
        }

        $storageKey = $this->storageKey($request, $key);
        $fingerprint = $this->fingerprint($request);

        $lock = $this->locks->lock($storageKey . ':lock', $this->lockSeconds());

        if (! $lock->get()) {
            throw ApiException::of(ErrorCode::IdempotencyKeyInFlight);
        }

        try {
            $stored = $this->cache->get($storageKey);

            if (is_array($stored)) {
                return $this->replay($stored, $fingerprint);
            }

            $response = $next($request);

            if ($response->getStatusCode() < 500) {
                $this->cache->put($storageKey, $this->snapshot($response, $fingerprint), $this->ttl());
            }

            return $response;
        } finally {
            $lock->release();
        }
    }

    private function storageKey(Request $request, string $key): string
    {
        return 'idempotency:' . hash('sha256', ActorKey::forRequest($request) . '|' . $key);
    }

    private function fingerprint(Request $request): string
    {
        return hash('sha256', $request->getMethod() . '|' . $request->path() . '|' . $request->getContent());
    }

    /**
     * @return array{fingerprint: string, status: int, headers: array<string, string>, content: string}
     */
    private function snapshot(Response $response, string $fingerprint): array
    {
        $headers = [];

        foreach (self::REPLAYED_HEADERS as $name) {
            $value = $response->headers->get($name);

            if ($value !== null) {
                $headers[$name] = $value;
            }
        }

        return [
            'fingerprint' => $fingerprint,
            'status' => $response->getStatusCode(),
            'headers' => $headers,
            'content' => (string) $response->getContent(),
        ];
    }

    /**
     * @param  array<mixed>  $stored
     */
    private function replay(array $stored, string $fingerprint): Response
    {
        if (($stored['fingerprint'] ?? null) !== $fingerprint) {
            throw ApiException::of(ErrorCode::IdempotencyKeyReused);
        }

        $status = is_int($stored['status'] ?? null) ? $stored['status'] : 200;
        $content = is_string($stored['content'] ?? null) ? $stored['content'] : '';

        /** @var array<string, string> $headers */
        $headers = is_array($stored['headers'] ?? null) ? $stored['headers'] : [];

        return new Response($content, $status, [...$headers, self::REPLAYED_HEADER => 'true']);
    }

    private function ttl(): int
    {
        $ttl = $this->config->get('api.idempotency.ttl');

        return is_int($ttl) ? $ttl : 86400;
    }

    private function lockSeconds(): int
    {
        $seconds = $this->config->get('api.idempotency.lock_seconds');

        return is_int($seconds) ? $seconds : 60;
    }
}
