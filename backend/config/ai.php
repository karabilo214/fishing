<?php

declare(strict_types=1);

// Explicit task routes only. Real models/providers await decision 0.3.4 and quality evaluation.
// Each route has primary_version, fallback_version (or null), attempt_timeout_seconds,
// total_timeout_seconds (at most 45, leaving headroom under the current 60s queue worker).
return [
    'routes' => [],
    // No paid transport until operator-approved limits and per-call upper estimates exist.
    // Decimal strings only; one currency, UTC periods. No implicit exchange rates.
    'budget' => ['enabled' => false, 'currency' => null, 'daily' => null, 'monthly' => null, 'disabled_tasks' => [], 'estimates' => []],
];
