<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Recommendation;

use DateInvalidTimeZoneException;
use DateTimeZone;
use IntlTimeZone;

final class IanaTimezone
{
    public static function accepts(mixed $value): bool
    {
        return self::resolve($value) !== null;
    }

    public static function resolve(mixed $value): ?DateTimeZone
    {
        // Require a named zone, never a numeric offset or ambiguous abbreviation.
        if (! is_string($value) || ($value !== 'UTC' && preg_match('~^[A-Za-z_+-]+(?:/[A-Za-z0-9_+-]+)+$~D', $value) !== 1)) {
            return null;
        }
        try {
            return new DateTimeZone($value);
        } catch (DateInvalidTimeZoneException) {
            // Some Linux tzdata installations omit legacy links. ICU retains their
            // equivalence with installed names, including historical DST rules.
            $system = false;
            $canonical = IntlTimeZone::getCanonicalID($value, $system);
            if (! $system) {
                return null;
            }
            foreach (DateTimeZone::listIdentifiers(DateTimeZone::ALL_WITH_BC) as $candidate) {
                if (IntlTimeZone::getCanonicalID($candidate) === $canonical) {
                    return new DateTimeZone($candidate);
                }
            }
            return null;
        }
    }
}
