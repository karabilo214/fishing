<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Domain;

use App\Shared\Contracts\Recommendation\IanaTimezone;
use DateTimeImmutable;
use DateTimeZone;
use InvalidArgumentException;

/** Calendar conversion uses the selected places' zones, independent of server/device time. */
final class TripCalendar
{
    public static function departure(string $localDate, string $timezone): TripTimeWindow
    {
        $zone = self::zone($timezone);
        if (preg_match('/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/D', $localDate) !== 1 || str_starts_with($localDate, '0000')) {
            throw new InvalidArgumentException('Expected a calendar date.');
        }
        $start = DateTimeImmutable::createFromFormat('!Y-m-d', $localDate, $zone);
        if ($start === false || $start->format('Y-m-d') !== $localDate) {
            throw new InvalidArgumentException('The date does not exist in this timezone.');
        }
        $end = $start->modify('+1 day')->setTime(0, 0);

        return new TripTimeWindow($start->setTimezone(new DateTimeZone('UTC')), $end->setTimezone(new DateTimeZone('UTC')));
    }

    public static function arrival(TripTimeWindow $departure, int $elapsedSeconds): TripTimeWindow
    {
        if ($elapsedSeconds < 0) {
            throw new InvalidArgumentException('Elapsed travel duration must be nonnegative.');
        }
        $start = $departure->start->getTimestamp();
        $end = $departure->end->getTimestamp();
        if ($elapsedSeconds > PHP_INT_MAX - max($end, 0)) {
            throw new InvalidArgumentException('Travel duration is outside the supported range.');
        }
        $first = $departure->start->setTimestamp($start + $elapsedSeconds);
        $last = $departure->end->setTimestamp($end + $elapsedSeconds);
        if ((int) $last->format('Y') > 9999) {
            throw new InvalidArgumentException('Arrival is outside the supported calendar.');
        }

        return new TripTimeWindow($first, $last);
    }

    /** @return array{start_date: string, end_date_exclusive: string, timezone: string} */
    public static function localDates(TripTimeWindow $window, string $timezone): array
    {
        $zone = self::zone($timezone);
        $start = $window->start->setTimezone($zone);
        // An exclusive midnight must not create an extra arrival date.
        $last = $window->end->modify('-1 microsecond')->setTimezone($zone);

        return [
            'start_date' => $start->format('Y-m-d'),
            'end_date_exclusive' => $last->modify('+1 day')->format('Y-m-d'),
            'timezone' => $zone->getName(),
        ];
    }

    private static function zone(string $timezone): DateTimeZone
    {
        return IanaTimezone::resolve($timezone) ?? throw new InvalidArgumentException('Expected a named IANA timezone.');
    }
}
