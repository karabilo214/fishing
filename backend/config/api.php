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
     * Idempotency-Key handling (spec §24, §27).
     * Responses are kept for "ttl" seconds; a concurrent duplicate waits for "lock_seconds" at most.
     */
    'idempotency' => [
        'store' => env('API_IDEMPOTENCY_STORE'),
        'ttl' => (int) env('API_IDEMPOTENCY_TTL', 86400),
        'lock_seconds' => 60,
    ],

];
