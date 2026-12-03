<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Sync;

/**
 * An entity validates original JSON values itself: HTTP string trimming and
 * empty-string conversion must not rewrite its immutable historical facts.
 */
interface PreservesJsonInput {}
