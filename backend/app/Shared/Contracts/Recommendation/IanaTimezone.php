<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Recommendation;

use DateInvalidTimeZoneException;
use DateTimeZone;

final class IanaTimezone
{
    public static function accepts(mixed $value): bool
    {
        // System tzdata can resolve backward links omitted from listIdentifiers().
        // Require a named zone, so offsets and ambiguous abbreviations stay invalid.
        if (! is_string($value) || ($value !== 'UTC' && preg_match('~^[A-Za-z_+-]+(?:/[A-Za-z0-9_+-]+)+$~D', $value) !== 1)) {
            return false;
        }
        try {
            new DateTimeZone($value);
            return true;
        } catch (DateInvalidTimeZoneException) {
            return false;
        }
    }
}
