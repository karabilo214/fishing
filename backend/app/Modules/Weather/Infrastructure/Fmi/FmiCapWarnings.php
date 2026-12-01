<?php

declare(strict_types=1);

namespace App\Modules\Weather\Infrastructure\Fmi;

use App\Modules\Weather\Domain\WeatherAlert;
use App\Modules\Weather\Domain\WeatherAlertsProvider;
use App\Modules\Weather\Domain\WeatherUnavailable;
use App\Modules\Weather\Infrastructure\ConditionalFeed;
use App\Shared\Contracts\Providers\GeoPoint;
use DateTimeImmutable;
use SimpleXMLElement;
use Throwable;

/**
 * Finnish Meteorological Institute warnings in CAP 1.2 (CC BY 4.0): an Atom feed of every
 * warning in effect for the next 0–5 days, each with its texts in Finnish, Swedish and English
 * and its areas as polygons. Cancelled and non-actual messages are not warnings.
 */
final readonly class FmiCapWarnings implements WeatherAlertsProvider
{
    public const string ID = 'fmi-cap-warnings';

    private const string URL = 'https://alerts.fmi.fi/cap/feed/atom_en-GB.xml';

    private const string CAP = 'urn:oasis:names:tc:emergency:cap:1.2';

    public function __construct(private ConditionalFeed $feed, private bool $enabled) {}

    public function id(): string
    {
        return self::ID;
    }

    public function enabled(): bool
    {
        return $this->enabled;
    }

    public function region(): GeoPoint
    {
        return new GeoPoint(62.0, 26.0);
    }

    public function current(float $timeoutSeconds): array
    {
        $body = $this->feed->get(self::ID, self::URL, [], ['Accept' => 'application/atom+xml'], $timeoutSeconds);
        try {
            $feed = new SimpleXMLElement($body);
            $alerts = [];
            foreach ($feed->entry as $entry) {
                foreach ($entry->content->children(self::CAP) as $alert) {
                    $parsed = $this->alert($alert);
                    if ($parsed !== null) {
                        $alerts[] = $parsed;
                    }
                }
            }

            return $alerts;
        } catch (Throwable $error) {
            throw new WeatherUnavailable('FMI warnings could not be parsed.', false, $error);
        }
    }

    private function alert(SimpleXMLElement $alert): ?WeatherAlert
    {
        $msgType = (string) $alert->msgType;
        if ((string) $alert->status !== 'Actual' || $msgType === 'Cancel' || ! isset($alert->info[0])) {
            return null;
        }
        $texts = [];
        $english = null;
        foreach ($alert->info as $info) {
            $language = strtolower(substr((string) $info->language, 0, 2)) ?: 'fi';
            $texts[$language] = [
                'headline' => self::text($info->headline),
                'description' => self::text($info->description),
                'consequences' => null,
                'instruction' => self::text($info->instruction),
            ];
            if ($language === 'en') {
                $english = $info;
            }
        }
        $first = $alert->info[0];
        $level = null;
        foreach ($first->parameter as $parameter) {
            if ((string) $parameter->valueName === 'color') {
                $level = WeatherAlert::level((string) $parameter->value);
            }
        }
        /** @var list<list<array{0: float, 1: float}>> $polygons */
        $polygons = [];
        $areas = [];
        foreach ($first->area as $area) {
            $areas[] = trim((string) $area->areaDesc);
            foreach ($area->polygon as $polygon) {
                $ring = self::ring((string) $polygon);
                if ($ring !== null) {
                    $polygons[] = $ring;
                }
            }
        }
        $code = trim((string) ($first->eventCode->value ?? ''));

        return new WeatherAlert(
            self::ID,
            trim((string) $alert->identifier),
            $code !== '' ? $code : trim((string) $first->event),
            self::text(($english ?? $first)->event),
            WeatherAlert::severity((string) $first->severity),
            self::text($first->certainty),
            self::text($first->urgency),
            $level,
            self::time($first->onset ?? $first->effective),
            self::time($first->expires),
            self::time($alert->sent),
            $areas === [] ? null : mb_substr(implode(', ', array_unique(array_filter($areas))), 0, 500),
            $polygons,
            $texts,
            self::text($first->web),
            (string) $alert->asXML(),
        );
    }

    /**
     * CAP polygon "lat,lon lat,lon ..." as a closed [longitude, latitude] ring.
     *
     * @return list<array{0: float, 1: float}>|null
     */
    private static function ring(string $value): ?array
    {
        $points = [];
        foreach (preg_split('/\s+/', trim($value)) ?: [] as $pair) {
            $parts = explode(',', $pair);
            if (count($parts) !== 2 || ! is_numeric($parts[0]) || ! is_numeric($parts[1])) {
                return null;
            }
            $points[] = [(float) $parts[1], (float) $parts[0]];
        }
        if (count($points) < 3) {
            return null;
        }
        if ($points[0] !== $points[count($points) - 1]) {
            $points[] = $points[0];
        }

        return count($points) >= 4 ? $points : null;
    }

    private static function text(?SimpleXMLElement $value): ?string
    {
        $text = trim((string) $value);

        return $text === '' ? null : $text;
    }

    private static function time(?SimpleXMLElement $value): ?DateTimeImmutable
    {
        $text = trim((string) $value);

        return $text === '' ? null : new DateTimeImmutable($text);
    }
}
