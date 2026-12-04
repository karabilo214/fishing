<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Recommendation;

use App\Shared\Contracts\Providers\GeoPoint;
use DateTimeImmutable;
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
        public ?GeoPoint $selectedPoint = null,
    ) {
        if (! Str::isUuid($waterbodyId) || ($userId !== null && ! Str::isUuid($userId))) {
            throw new InvalidArgumentException('Invalid facts identity.');
        }
        if ($selectedPoint !== null && (! is_finite($selectedPoint->latitude) || ! is_finite($selectedPoint->longitude))) {
            throw new InvalidArgumentException('Invalid selected fishing point.');
        }
        $zone = IanaTimezone::resolve($timezone);
        if ($zone === null) {
            throw new InvalidArgumentException('IANA timezone required.');
        }
        $start = DateTimeImmutable::createFromFormat('!Y-m-d', $date, $zone);
        if ($start === false || $start->format('Y-m-d') !== $date) {
            throw new InvalidArgumentException('Invalid facts date.');
        }
        $this->start = $start;
        $this->end = $start->modify('+1 day');
    }
}
