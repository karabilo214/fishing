<?php

declare(strict_types=1);

namespace Tests\Unit\TripPlanning;

use App\Modules\TripPlanning\Domain\TripCalendar;
use InvalidArgumentException;
use PHPUnit\Framework\TestCase;

final class TripCalendarTest extends TestCase
{
    public function test_departure_preserves_short_and_long_local_days(): void
    {
        $spring = TripCalendar::departure('2026-03-29', 'Europe/Berlin');
        $autumn = TripCalendar::departure('2026-10-25', 'Europe/Berlin');
        self::assertSame(23 * 3600, $spring->end->getTimestamp() - $spring->start->getTimestamp());
        self::assertSame(25 * 3600, $autumn->end->getTimestamp() - $autumn->start->getTimestamp());
        self::assertSame('2026-03-28T23:00:00+00:00', $spring->start->format(DATE_ATOM));
    }

    public function test_elapsed_duration_crosses_dst_as_seconds_and_destination_dates_ignore_server_zone(): void
    {
        $departure = TripCalendar::departure('2026-03-28', 'Europe/Berlin');
        $arrival = TripCalendar::arrival($departure, 3 * 86400);
        self::assertSame(3 * 86400, $arrival->start->getTimestamp() - $departure->start->getTimestamp());
        self::assertSame([
            'start_date' => '2026-03-30', 'end_date_exclusive' => '2026-04-01', 'timezone' => 'America/New_York',
        ], TripCalendar::localDates($arrival, 'America/New_York'));
    }

    public function test_exclusive_midnight_is_not_an_extra_day(): void
    {
        $day = TripCalendar::departure('2026-12-02', 'UTC');
        self::assertSame(['start_date' => '2026-12-02', 'end_date_exclusive' => '2026-12-03', 'timezone' => 'UTC'], TripCalendar::localDates(TripCalendar::arrival($day, 0), 'UTC'));
    }

    public function test_nonexistent_calendar_date_is_rejected(): void
    {
        $this->expectException(InvalidArgumentException::class);
        TripCalendar::departure('2026-02-30', 'Europe/Berlin');
    }

    public function test_skipped_local_date_is_rejected(): void
    {
        $this->expectException(InvalidArgumentException::class);
        TripCalendar::departure('2011-12-30', 'Pacific/Apia');
    }

    public function test_fixed_offset_does_not_impersonate_a_timezone(): void
    {
        $this->expectException(InvalidArgumentException::class);
        TripCalendar::departure('2026-12-02', '+02:00');
    }

    public function test_negative_duration_is_rejected(): void
    {
        $this->expectException(InvalidArgumentException::class);
        TripCalendar::arrival(TripCalendar::departure('2026-12-02', 'UTC'), -1);
    }

    public function test_overflowing_duration_is_rejected(): void
    {
        $this->expectException(InvalidArgumentException::class);
        TripCalendar::arrival(TripCalendar::departure('2026-12-02', 'UTC'), PHP_INT_MAX);
    }
}
