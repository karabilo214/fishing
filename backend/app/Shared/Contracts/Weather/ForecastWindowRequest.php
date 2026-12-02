<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Weather;

use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Recommendation\IanaTimezone;
use DateTimeImmutable;
use DateTimeZone;
use InvalidArgumentException;
use Throwable;

/** Explicit instants, not a departure-date-to-arrival policy. End is exclusive. */
final readonly class ForecastWindowRequest
{
    public GeoPoint $location;
    public DateTimeImmutable $startAt;
    public DateTimeImmutable $endAt;
    public DateTimeZone $zone;

    public function __construct(GeoPoint $location, DateTimeImmutable $startAt, DateTimeImmutable $endAt, public string $timezone)
    {
        $zone = IanaTimezone::resolve($timezone);
        if (! is_finite($location->latitude) || ! is_finite($location->longitude) || $zone === null || $startAt >= $endAt) {
            throw new InvalidArgumentException('Valid forecast window coordinates, interval and IANA timezone required.');
        }
        $this->location = new GeoPoint(round($location->latitude, 2), round($location->longitude, 2));
        $utc = new DateTimeZone('UTC');
        $this->startAt = $startAt->setTimezone($utc);
        $this->endAt = $endAt->setTimezone($utc);
        $this->zone = $zone;
    }

    public static function parseUtc(mixed $value): ?DateTimeImmutable
    {
        if (! is_string($value) || preg_match('/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|\+00:00)$/D', $value) !== 1) {
            return null;
        }
        try {
            $instant = new DateTimeImmutable($value);
            $errors = DateTimeImmutable::getLastErrors();
            return $errors !== false && ($errors['warning_count'] > 0 || $errors['error_count'] > 0) ? null : $instant->setTimezone(new DateTimeZone('UTC'));
        } catch (Throwable) {
            return null;
        }
    }

    public static function utc(DateTimeImmutable $time): string
    {
        $utc = $time->setTimezone(new DateTimeZone('UTC'));
        $fraction = rtrim($utc->format('u'), '0');
        return $utc->format('Y-m-d\TH:i:s') . ($fraction === '' ? '' : '.' . $fraction) . 'Z';
    }
}
