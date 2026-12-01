<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Recommendation;

use DateTimeImmutable;
use DateTimeZone;
use Illuminate\Support\Str;
use InvalidArgumentException;

/** User identity is supplied by a trusted authenticated caller, never copied into facts. */
final readonly class DailyFactsRequest
{
    public DateTimeImmutable $start;
    public DateTimeImmutable $end;

    public function __construct(
        public string $waterbodyId,
        public string $date,
        public string $timezone,
        public DateTimeImmutable $collectedAt,
        public ?string $userId = null,
    ) {
        if (! Str::isUuid($waterbodyId) || ($userId !== null && ! Str::isUuid($userId))) {
            throw new InvalidArgumentException('Invalid facts identity.');
        }
        if (! in_array($timezone, DateTimeZone::listIdentifiers(DateTimeZone::ALL_WITH_BC), true)) {
            throw new InvalidArgumentException('IANA timezone required.');
        }
        $zone = new DateTimeZone($timezone);
        $start = DateTimeImmutable::createFromFormat('!Y-m-d', $date, $zone);
        if ($start === false || $start->format('Y-m-d') !== $date) {
            throw new InvalidArgumentException('Invalid facts date.');
        }
        $this->start = $start;
        $this->end = $start->modify('+1 day');
    }
}
