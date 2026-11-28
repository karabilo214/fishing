<?php

declare(strict_types=1);

return [

    /*
     * Default request limit for the API, per authenticated user (or per IP for guests).
     * Endpoint-specific limiters (login, AI generation, uploads) are defined by modules.
     */
    'rate_limit' => [
        'per_minute' => (int) env('API_RATE_LIMIT_PER_MINUTE', 120),
    ],

    /*
     * Reverse proxies (Caddy, nginx) whose X-Forwarded-* headers are trusted for the client IP
     * and scheme. Comma-separated CIDRs; empty in local development.
     */
    'trusted_proxies' => array_values(array_filter(array_map(trim(...), explode(',', (string) env('TRUSTED_PROXIES', ''))))),

    /*
     * Idempotency-Key handling (spec §24, §27).
     * Responses are kept for "ttl" seconds; a concurrent duplicate waits for "lock_seconds" at most.
     */
    'idempotency' => [
        'store' => env('API_IDEMPOTENCY_STORE'),
        'ttl' => (int) env('API_IDEMPOTENCY_TTL', 86400),
        'lock_seconds' => 60,
    ],

];
