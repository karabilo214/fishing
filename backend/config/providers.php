<?php

declare(strict_types=1);

/*
 * External data providers (roadmap 2.1, spec §31). Registry entries live in
 * `data_providers`; these are the shared call and cache policies.
 */
return [
    'circuit' => [
        // Failures within the window that open the circuit.
        'failure_threshold' => (int) env('PROVIDER_CIRCUIT_FAILURES', 5),
        'window_seconds' => (int) env('PROVIDER_CIRCUIT_WINDOW', 60),
        // How long an open circuit skips the provider before one probe is allowed.
        'cooldown_seconds' => (int) env('PROVIDER_CIRCUIT_COOLDOWN', 60),
    ],

    // Pause before a retry grows linearly with the attempt number.
    'retry_backoff_ms' => (int) env('PROVIDER_RETRY_BACKOFF_MS', 200),

    'journal_retention_days' => 30,

    // Concurrent identical fetches wait for the first one (deduplication).
    'dedupe' => ['lock_seconds' => 30, 'wait_seconds' => 10],

    // TTL per data type in seconds (§31). A provider's licence limit, when set, wins.
    'cache_ttl' => [
        'biodiversity' => 604800,
        'weather' => 1800,
        'forecast' => 7200,
        'astronomy' => 86400,
        'hydrology' => 3600,
        'elevation' => 2592000,
        'routing' => 3600,
        'geometry' => 1209600,
        'bathymetry' => 2592000,
    ],
];
