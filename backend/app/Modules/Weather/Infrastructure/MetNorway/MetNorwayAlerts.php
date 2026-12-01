<?php

declare(strict_types=1);

namespace App\Modules\Weather\Infrastructure\MetNorway;

use App\Modules\Weather\Domain\WeatherAlert;
use App\Modules\Weather\Domain\WeatherAlertsProvider;
use App\Modules\Weather\Domain\WeatherUnavailable;
use App\Modules\Weather\Infrastructure\ConditionalFeed;
use App\Shared\Contracts\Providers\GeoPoint;
use DateTimeImmutable;
use Throwable;

/**
 * MET Norway MetAlerts 2.0 (CC BY 4.0): every warning in effect for Norway, its waters and
 * Svalbard, as GeoJSON with CAP properties. The same terms as Locationforecast apply, so it
 * is enabled by the same identifying User-Agent. Texts are fetched in Norwegian and English.
 */
final readonly class MetNorwayAlerts implements WeatherAlertsProvider
{
    public const string ID = 'met-norway-metalerts-2.0';

    private const string URL = 'https://api.met.no/weatherapi/metalerts/2.0/current.json';

    /** Feed language => stored language code. */
    private const array LANGUAGES = ['no' => 'nb', 'en' => 'en'];

    public function __construct(private ConditionalFeed $feed, private ?string $userAgent) {}

    public function id(): string
    {
        return self::ID;
    }

    public function enabled(): bool
    {
        return $this->userAgent !== null && trim($this->userAgent) !== '';
    }

    public function region(): GeoPoint
    {
        return new GeoPoint(61.0, 9.0);
    }

    public function current(float $timeoutSeconds): array
    {
        if (! $this->enabled()) {
            throw new WeatherUnavailable('MET Norway is not configured.');
        }
        /** @var array<string, array<string, array<string, mixed>>> $features id => language => feature */
        $features = [];
        foreach (self::LANGUAGES as $feedLanguage => $language) {
            $body = $this->feed->get(self::ID . ':' . $feedLanguage, self::URL, ['lang' => $feedLanguage], [
                'User-Agent' => (string) $this->userAgent,
                'Accept' => 'application/json',
            ], $timeoutSeconds);
            try {
                /** @var array{features: list<array<string, mixed>>} $json */
                $json = json_decode($body, true, 64, JSON_THROW_ON_ERROR);
            } catch (Throwable $error) {
                throw new WeatherUnavailable('MetAlerts response could not be parsed.', false, $error);
            }
            foreach ($json['features'] as $feature) {
                $properties = $feature['properties'] ?? null;
                if (is_array($properties) && is_string($properties['id'] ?? null)) {
                    $features[$properties['id']][$language] = $feature;
                }
            }
        }
        $alerts = [];
        foreach ($features as $id => $byLanguage) {
            $alert = $this->alert($id, $byLanguage);
            if ($alert !== null) {
                $alerts[] = $alert;
            }
        }

        return $alerts;
    }

    /** @param array<string, array<string, mixed>> $byLanguage */
    private function alert(string $id, array $byLanguage): ?WeatherAlert
    {
        $feature = $byLanguage['en'] ?? array_values($byLanguage)[0] ?? null;
        if ($feature === null || ! is_array($feature['properties'] ?? null)) {
            return null;
        }
        /** @var array<string, mixed> $p */
        $p = $feature['properties'];
        if (($p['status'] ?? 'Actual') !== 'Actual' || ($p['type'] ?? null) === 'Cancel') {
            return null;
        }
        $texts = [];
        foreach ($byLanguage as $language => $localised) {
            /** @var array<string, mixed> $lp */
            $lp = $localised['properties'];
            $texts[$language] = [
                'headline' => self::text($lp['title'] ?? null),
                'description' => self::text($lp['description'] ?? null),
                'consequences' => self::text($lp['consequences'] ?? null),
                'instruction' => self::text($lp['instruction'] ?? null),
            ];
        }
        /** @var array{interval?: list<string>} $when */
        $when = is_array($feature['when'] ?? null) ? $feature['when'] : [];
        $interval = $when['interval'] ?? [];

        return new WeatherAlert(
            self::ID,
            $id,
            self::text($p['event'] ?? null) ?? 'unknown',
            self::text($p['eventAwarenessName'] ?? null),
            WeatherAlert::severity(is_string($p['severity'] ?? null) ? $p['severity'] : null),
            self::text($p['certainty'] ?? null),
            self::text($p['urgency'] ?? null),
            WeatherAlert::level(is_string($p['awareness_level'] ?? null) ? $p['awareness_level'] : (is_string($p['riskMatrixColor'] ?? null) ? $p['riskMatrixColor'] : null)),
            isset($interval[0]) ? new DateTimeImmutable($interval[0]) : null,
            isset($interval[1]) ? new DateTimeImmutable($interval[1]) : null,
            null, // MetAlerts GeoJSON carries no issue time
            self::text($p['area'] ?? null),
            self::polygons(is_array($feature['geometry'] ?? null) ? $feature['geometry'] : []),
            $texts,
            self::text($p['web'] ?? null),
            json_encode($byLanguage, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE),
        );
    }

    /**
     * Outer rings of a GeoJSON Polygon or MultiPolygon.
     *
     * @param array<mixed> $geometry
     * @return list<list<array{0: float, 1: float}>>
     */
    private static function polygons(array $geometry): array
    {
        $coordinates = $geometry['coordinates'] ?? null;
        if (! is_array($coordinates)) {
            return [];
        }
        $polygons = match ($geometry['type'] ?? null) {
            'Polygon' => [$coordinates],
            'MultiPolygon' => $coordinates,
            default => [],
        };
        $rings = [];
        foreach ($polygons as $polygon) {
            if (! is_array($polygon) || ! is_array($polygon[0] ?? null)) {
                continue;
            }
            $ring = [];
            foreach ($polygon[0] as $point) {
                if (is_array($point) && is_numeric($point[0] ?? null) && is_numeric($point[1] ?? null)) {
                    $ring[] = [(float) $point[0], (float) $point[1]];
                }
            }
            if (count($ring) >= 4) {
                $rings[] = $ring;
            }
        }

        return $rings;
    }

    private static function text(mixed $value): ?string
    {
        $text = is_string($value) ? trim($value) : '';

        return $text === '' ? null : $text;
    }
}
