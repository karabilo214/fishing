<?php

declare(strict_types=1);

// Explicit task routes only. Real models/providers await decision 0.3.4 and quality evaluation.
// Each route has primary_version, fallback_version (or null), attempt_timeout_seconds,
// total_timeout_seconds (at most 45, leaving headroom under the current 60s queue worker).
return ['routes' => []];
