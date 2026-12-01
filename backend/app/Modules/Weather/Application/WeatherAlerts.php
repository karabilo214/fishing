<?php

declare(strict_types=1);

namespace App\Modules\Weather\Application;

use App\Modules\Weather\Domain\Coordinates;
use App\Modules\Weather\Domain\WeatherAlert;
use App\Modules\Weather\Domain\WeatherAlertsProvider;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Providers\ProviderDefinition;
use App\Shared\Contracts\Providers\ProviderKind;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use DateTimeImmutable;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/**
 * Official weather warnings (spec §4, roadmap 2.2.3): never smoothed, merged or re-graded.
 *
 * A scheduled refresh reads each enabled feed through the provider registry and replaces that
 * provider's stored set with what is in effect now, so updated and cancelled warnings vanish
 * with the feed. A feed that fails keeps its last set: an outage must not hide a warning.
 * Readers get every unexpired warning whose area contains the point, most severe first.
 */
final readonly class WeatherAlerts
{
    /** @param list<WeatherAlertsProvider> $providers */
    public function __construct(private array $providers, private ProviderCalls $calls, private ConnectionInterface $db) {}

    /** @return array<string, int|string> provider id => number of warnings stored, or "failed"/"skipped" */
    public function refresh(DateTimeImmutable $now): array
    {
        $result = [];
        foreach ($this->providers as $provider) {
            if (! $provider->enabled()) {
                $result[$provider->id()] = 'skipped';

                continue;
            }
            try {
                /** @var list<WeatherAlert> $alerts */
                $alerts = $this->calls->call(
                    ProviderKind::WeatherAlerts,
                    $provider->region(),
                    'alerts',
                    static fn(ProviderDefinition $p): array => $provider->current($p->timeoutSeconds),
                    [$provider->id()],
                )->value;
            } catch (ProviderUnavailable) {
                $result[$provider->id()] = 'failed';

                continue;
            }
            $this->replace($provider->id(), $alerts, $now);
            $result[$provider->id()] = count($alerts);
        }

        return $result;
    }

    /** @return list<stdClass> unexpired warnings covering the point, most severe first */
    public function at(Coordinates $at, DateTimeImmutable $now): array
    {
        $rows = $this->db->select(
            "SELECT a.provider_id, a.source_id, a.event, a.event_name, a.severity, a.certainty, a.urgency, a.level,
                    a.onset, a.expires, a.sent, a.area_description, a.texts, a.web, p.attribution, p.licence
             FROM weather_alerts a
             JOIN data_providers p ON p.id = a.provider_id
             WHERE ST_Intersects(a.area, ST_SetSRID(ST_MakePoint(?, ?), 4326))
               AND (a.expires IS NULL OR a.expires > ?)
             ORDER BY CASE a.severity WHEN 'extreme' THEN 4 WHEN 'severe' THEN 3 WHEN 'moderate' THEN 2 WHEN 'minor' THEN 1 ELSE 0 END DESC,
                      a.onset NULLS FIRST, a.provider_id, a.source_id",
            [$at->longitude, $at->latitude, $now->format('Y-m-d H:i:sP')],
        );

        return array_values(array_filter($rows, static fn(mixed $row): bool => $row instanceof stdClass));
    }

    /**
     * Warning services responsible for the point (enabled and configured), so an empty list of
     * warnings can be told apart from a place no service warns for.
     *
     * @return list<array{id: string, attribution: string}>
     */
    public function coveredBy(Coordinates $at): array
    {
        $configured = array_map(static fn(WeatherAlertsProvider $p): string => $p->id(), array_values(array_filter($this->providers, static fn(WeatherAlertsProvider $p): bool => $p->enabled())));
        if ($configured === []) {
            return [];
        }
        $rows = $this->db->select(
            'SELECT DISTINCT p.id, p.attribution
             FROM data_providers p
             JOIN provider_coverage c ON c.provider_id = p.id
             WHERE p.kind = ? AND p.enabled
               AND (c.area IS NULL OR ST_Intersects(c.area, ST_SetSRID(ST_MakePoint(?, ?), 4326)))
             ORDER BY p.id',
            [ProviderKind::WeatherAlerts->value, $at->longitude, $at->latitude],
        );
        $out = [];
        foreach ($rows as $row) {
            if ($row instanceof stdClass && is_string($row->id) && is_string($row->attribution) && in_array($row->id, $configured, true)) {
                $out[] = ['id' => $row->id, 'attribution' => $row->attribution];
            }
        }

        return $out;
    }

    /** @param list<WeatherAlert> $alerts */
    private function replace(string $provider, array $alerts, DateTimeImmutable $now): void
    {
        $this->db->transaction(function () use ($provider, $alerts, $now): void {
            $this->db->table('weather_alerts')->where('provider_id', $provider)->delete();
            foreach ($alerts as $alert) {
                $this->db->insert(
                    'INSERT INTO weather_alerts (provider_id, source_id, event, event_name, severity, certainty, urgency, level,
                        onset, expires, sent, area_description, area, texts, web, original, fetched_at)
                     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?,
                        CASE WHEN ?::text IS NULL THEN NULL
                             ELSE ST_Multi(ST_CollectionExtract(ST_MakeValid(ST_GeomFromText(?, 4326)), 3)) END,
                        ?::jsonb, ?, ?, ?)
                     ON CONFLICT (provider_id, source_id) DO NOTHING',
                    [
                        $provider,
                        mb_substr($alert->sourceId, 0, 255),
                        mb_substr($alert->event, 0, 64),
                        $alert->eventName === null ? null : mb_substr($alert->eventName, 0, 255),
                        $alert->severity,
                        $alert->certainty === null ? null : mb_substr($alert->certainty, 0, 16),
                        $alert->urgency === null ? null : mb_substr($alert->urgency, 0, 16),
                        $alert->level,
                        $alert->onset?->format('Y-m-d H:i:sP'),
                        $alert->expires?->format('Y-m-d H:i:sP'),
                        $alert->sent?->format('Y-m-d H:i:sP'),
                        $alert->areaDescription,
                        self::wkt($alert->polygons),
                        self::wkt($alert->polygons),
                        json_encode($alert->texts, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE),
                        $alert->web === null ? null : mb_substr($alert->web, 0, 500),
                        $alert->original,
                        $now->format('Y-m-d H:i:sP'),
                    ],
                );
            }
        });
    }

    /** @param list<list<array{0: float, 1: float}>> $polygons */
    private static function wkt(array $polygons): ?string
    {
        if ($polygons === []) {
            return null;
        }
        $parts = array_map(
            static fn(array $ring): string => '((' . implode(',', array_map(static fn(array $p): string => $p[0] . ' ' . $p[1], $ring)) . '))',
            $polygons,
        );

        return 'MULTIPOLYGON(' . implode(',', $parts) . ')';
    }
}
