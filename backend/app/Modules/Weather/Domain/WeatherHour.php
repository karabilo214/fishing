<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use DateTimeImmutable;

/**
 * One forecast hour in base units (UTC, K, Pa, m/s, degrees, fractions, metres).
 * Every value may be unknown; unknown is never replaced by zero.
 */
final readonly class WeatherHour
{
    public function __construct(
        public DateTimeImmutable $time,
        public ?float $airTemperature,
        public ?float $seaLevelPressure,
        public ?float $windSpeed,
        public ?float $windGust,
        public ?float $windDirection,
        public ?float $relativeHumidity,
        public ?float $cloudCover,
        public ?float $precipitationNextHour,
        public ?float $thunderProbability,
        public ?string $symbol,
    ) {}

    /**
     * Plain values for a serializing cache (objects are not allowed back from it).
     *
     * @return array{t: int, v: list<float|null>, s: string|null}
     */
    public function toArray(): array
    {
        return [
            't' => $this->time->getTimestamp(),
            'v' => [
                $this->airTemperature, $this->seaLevelPressure, $this->windSpeed, $this->windGust, $this->windDirection,
                $this->relativeHumidity, $this->cloudCover, $this->precipitationNextHour, $this->thunderProbability,
            ],
            's' => $this->symbol,
        ];
    }

    /** @param array{t: int, v: list<float|null>, s: string|null} $data */
    public static function fromArray(array $data): self
    {
        $v = $data['v'];

        return new self(
            new DateTimeImmutable('@' . $data['t']),
            $v[0] ?? null,
            $v[1] ?? null,
            $v[2] ?? null,
            $v[3] ?? null,
            $v[4] ?? null,
            $v[5] ?? null,
            $v[6] ?? null,
            $v[7] ?? null,
            $v[8] ?? null,
            $data['s'],
        );
    }
}
