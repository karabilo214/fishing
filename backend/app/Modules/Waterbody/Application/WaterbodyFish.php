<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Modules\Waterbody\Infrastructure\Biodiversity\GbifFish;
use App\Modules\Waterbody\Infrastructure\Biodiversity\LakeFishReports;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ImportedDatasetAccess;
use App\Shared\Contracts\Providers\ProviderCache;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Providers\ProviderDefinition;
use App\Shared\Contracts\Providers\ProviderKind;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use Illuminate\Database\ConnectionInterface;
use stdClass;

final readonly class WaterbodyFish
{
    public function __construct(
        private ConnectionInterface $db,
        private GbifFish $adapter,
        private ProviderCalls $calls,
        private ProviderCache $cache,
        private ImportedDatasetAccess $access,
        private LakeFishReports $reports,
        private BasinFish $basins,
    ) {}

    /** @return array<string, mixed>|null */
    public function forWaterbody(string $id): ?array
    {
        $lake = $this->db->selectOne('SELECT source, source_id, country_code, ST_AsText(ST_Envelope(COALESCE(geom,river_centerline))) AS bbox, geom IS NOT NULL AS has_surface,
            ST_Y(centroid) AS lat, ST_X(centroid) AS lon
            FROM waterbodies WHERE id = ?', [$id]);
        if (! $lake instanceof stdClass || ! is_string($lake->bbox) || ! is_numeric($lake->lat) || ! is_numeric($lake->lon)) {
            return null;
        }
        $curated = $this->reports->find(is_string($lake->source) ? $lake->source : '', is_string($lake->source_id) ? $lake->source_id : '', is_string($lake->country_code) ? $lake->country_code : '');
        $context = $this->basins->forWaterbody($id);
        $unknown = [...$context, 'waterbody_id' => $id, 'status' => $curated === [] ? 'unknown' : 'observed', 'species' => $curated, 'checked_at' => now()->toIso8601String(), 'truncated' => false];
        if (! $lake->has_surface) {
            return [...$unknown, 'reason' => 'river_surface_unknown'];
        }
        if (! $this->access->allows(GbifFish::ID)) {
            return [...$unknown, 'reason' => 'provider_disabled'];
        }
        try {
            /** @var array{waterbody_id:string,status:string,species:list<array{scientific_name:string,evidence:list<array<string,mixed>>}>,checked_at:string,truncated:bool} $live */
            $live = $this->cache->remember('biodiversity', $id, function () use ($id, $lake): array {
                $page = $this->calls->call(
                    ProviderKind::Biodiversity,
                    new GeoPoint((float) $lake->lat, (float) $lake->lon),
                    'waterbody_fish',
                    fn(ProviderDefinition $p): array => $this->adapter->fetch($lake->bbox, $p->timeoutSeconds),
                    [GbifFish::ID],
                )->value;
                $species = [];
                foreach ($page['records'] as $record) {
                    $name = $record['species'] ?? null;
                    $key = $record['key'] ?? null;
                    $lat = $record['decimalLatitude'] ?? null;
                    $lon = $record['decimalLongitude'] ?? null;
                    $licence = $record['license'] ?? '';
                    if (! is_string($name) || ! preg_match('/^[A-Z][a-z]+ [a-z]+$/D', $name)
                        || ! is_int($key) || ! is_numeric($lat) || ! is_numeric($lon)
                        || ! is_finite((float) $lat) || ! is_finite((float) $lon)
                        || abs((float) $lat) > 90 || abs((float) $lon) > 180
                        || ($record['occurrenceStatus'] ?? 'PRESENT') !== 'PRESENT'
                        || ! is_string($licence) || ! preg_match('~^https?://creativecommons.org/(?:publicdomain/zero/1\.0|licenses/by/4\.0)/~', $licence)
                        || in_array($record['basisOfRecord'] ?? '', ['FOSSIL_SPECIMEN', 'LIVING_SPECIMEN'], true)) {
                        continue;
                    }
                    $inside = $this->db->selectOne('SELECT ST_Covers(geom, ST_SetSRID(ST_MakePoint(?, ?),4326)) AS inside FROM waterbodies WHERE id = ?', [(float) $lon, (float) $lat, $id]);
                    if (! $inside instanceof stdClass || $inside->inside !== true) {
                        continue;
                    }
                    $species[$name] ??= ['scientific_name' => $name, 'evidence' => []];
                    $species[$name]['evidence'][(string) $key] = [
                        'url' => 'https://www.gbif.org/occurrence/' . $key, 'licence' => $licence,
                        'dataset_key' => is_string($record['datasetKey'] ?? null) ? $record['datasetKey'] : null,
                        'date' => is_string($record['eventDate'] ?? null) ? $record['eventDate'] : null,
                        'coordinate_uncertainty_m' => is_numeric($record['coordinateUncertaintyInMeters'] ?? null) ? (float) $record['coordinateUncertaintyInMeters'] : null,
                        'scope' => 'published_coordinate_within_waterbody_outline',
                    ];
                }
                ksort($species);
                foreach ($species as &$item) {
                    $item['evidence'] = array_values($item['evidence']);
                }

                return ['waterbody_id' => $id, 'status' => $species === [] ? 'unknown' : 'observed',
                    'species' => array_values($species), 'checked_at' => now()->toIso8601String(), 'truncated' => $page['truncated']];
            });
            $merged = [];
            foreach ([...$curated, ...$live['species']] as $item) {
                $name = $item['scientific_name'];
                $merged[$name] ??= ['scientific_name' => $name, 'evidence' => []];
                $merged[$name]['evidence'] = [...$merged[$name]['evidence'], ...$item['evidence']];
            }
            ksort($merged);

            return [...$live, ...$context, 'status' => $merged === [] ? 'unknown' : 'observed', 'species' => array_values($merged)];
        } catch (ProviderUnavailable) {
            return [...$unknown, 'reason' => 'provider_unavailable'];
        }
    }
}
