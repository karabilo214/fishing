<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use DateTimeImmutable;

/**
 * One official warning as the issuing service published it (spec §4: never smoothed).
 *
 * Severity, certainty, urgency and level are copied, not recomputed; texts are kept per
 * language exactly as issued; `original` is the source document of the warning.
 */
final readonly class WeatherAlert
{
    /**
     * @param array<string, array{headline: string|null, description: string|null, consequences: string|null, instruction: string|null}> $texts language => texts
     * @param list<list<array{0: float, 1: float}>> $polygons outer rings as [longitude, latitude] pairs
     */
    public function __construct(
        public string $provider,
        public string $sourceId,
        public string $event,
        public ?string $eventName,
        public string $severity,
        public ?string $certainty,
        public ?string $urgency,
        public ?string $level,
        public ?DateTimeImmutable $onset,
        public ?DateTimeImmutable $expires,
        public ?DateTimeImmutable $sent,
        public ?string $areaDescription,
        public array $polygons,
        public array $texts,
        public ?string $web,
        public string $original,
    ) {}

    /** The colour level of the common European scale, when the source gives one. */
    public static function level(?string $value): ?string
    {
        $value = strtolower(trim((string) $value));
        foreach (['green', 'yellow', 'orange', 'red'] as $level) {
            if (str_contains($value, $level)) {
                return $level;
            }
        }

        return null;
    }

    /** CAP severity in lower case; anything else is "unknown", never guessed. */
    public static function severity(?string $value): string
    {
        $value = strtolower(trim((string) $value));

        return in_array($value, ['minor', 'moderate', 'severe', 'extreme'], true) ? $value : 'unknown';
    }
}
