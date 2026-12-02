<?php

declare(strict_types=1);

// Explicit task routes only. Providers chosen in ADR-0043; exact models/routes still require quality evaluation.
// Each route has primary_version, fallback_version (or null), attempt_timeout_seconds,
// total_timeout_seconds (at most 45, leaving headroom under the current 60s queue worker).
return [
    'routes' => [],
    'providers' => [
        'openai' => ['enabled' => env('AI_OPENAI_ENABLED', false), 'api_key' => env('OPENAI_API_KEY')],
        'anthropic' => ['enabled' => env('AI_ANTHROPIC_ENABLED', false), 'api_key' => env('ANTHROPIC_API_KEY')],
    ],
    // No paid transport until operator-approved limits and per-call upper estimates exist.
    // Decimal strings only; one currency, UTC periods. No implicit exchange rates.
    'budget' => ['enabled' => false, 'currency' => null, 'daily' => null, 'monthly' => null, 'disabled_tasks' => [], 'estimates' => []],
];
