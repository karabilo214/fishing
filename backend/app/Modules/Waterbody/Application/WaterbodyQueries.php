<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Modules\Waterbody\Domain\DepthMode;
use Illuminate\Database\ConnectionInterface;
use stdClass;
use UnexpectedValueException;

/** Read side for waterbody search. Distances are geodesic metres to the shoreline. */
final readonly class WaterbodyQueries
{
    /** The outline source's own name wins; another source only fills a missing one. */
    private const string COLUMNS = 'w.id, w.source, w.source_id, COALESCE(w.name, n.name) AS name,
        CASE WHEN w.name IS NOT NULL THEN w.source ELSE n.dataset_id END AS name_source, w.country_code, w.kind, w.area_m2,
        w.shore_length_m, w.volume_m3, w.volume_status, w.depth_avg_m, w.depth_avg_status, w.elevation_m,
        ST_Y(w.centroid) AS centroid_lat, ST_X(w.centroid) AS centroid_lon';

    /** The best name of other sources: SYKE before OSM (priority), then a stable order. */
    public const string NAMES = 'LEFT JOIN LATERAL (SELECT wn.name, wn.dataset_id FROM waterbody_names wn
        WHERE wn.waterbody_id = w.id ORDER BY wn.priority, wn.dataset_id LIMIT 1) n ON true';

    public function __construct(private ConnectionInterface $db) {}

    /** @return list<WaterbodyView> */
    public function nearby(float $latitude, float $longitude, float $radiusM, int $limit): array
    {
        // Bounding-box prefilter in degrees (uses the GiST index), then exact geodesic distance.
        $latDelta = $radiusM / 111_320.0;
        $lonDelta = $radiusM / (111_320.0 * max(cos(deg2rad($latitude)), 0.01));

        $rows = $this->db->select(
            'SELECT ' . self::COLUMNS . ', d.distance_m FROM waterbodies w ' . self::NAMES . '
             CROSS JOIN LATERAL (SELECT ST_Distance(w.geom::geography, ST_SetSRID(ST_MakePoint(?, ?), 4326)::geography) AS distance_m) d
             WHERE w.geom && ST_MakeEnvelope(?, ?, ?, ?, 4326) AND d.distance_m <= ?
             ORDER BY d.distance_m, w.area_m2 DESC, w.id LIMIT ?',
            [$longitude, $latitude, $longitude - $lonDelta, $latitude - $latDelta, $longitude + $lonDelta, $latitude + $latDelta, $radiusM, $limit],
        );

        $views = [];
        foreach ($rows as $row) {
            if ($row instanceof stdClass) {
                $views[] = WaterbodyView::fromRow($row);
            }
        }

        return $views;
    }

    public function find(string $id, float $simplifyTolerance = 0.0001): ?WaterbodyView
    {
        $row = $this->db->selectOne(
            'SELECT ' . self::COLUMNS . ', ST_AsGeoJSON(ST_Multi(ST_SimplifyPreserveTopology(w.geom, ?)), 6) AS geometry
             FROM waterbodies w ' . self::NAMES . ' WHERE w.id = ?',
            [$simplifyTolerance, $id],
        );

        return $row instanceof stdClass ? WaterbodyView::fromRow($row) : null;
    }

    /** Measured depth layers (mode A) or the overall depth with its status; null if unknown id. */
    public function depths(string $id): ?WaterbodyDepths
    {
        $waterbody = $this->db->selectOne('SELECT id, source, depth_avg_m, depth_avg_status FROM waterbodies WHERE id = ?', [$id]);
        if (! $waterbody instanceof stdClass) {
            return null;
        }
        $zones = [];
        $datasetIds = [];
        foreach ($this->db->select(
            // Layers are simplified at import; five decimals are about one metre.
            'SELECT dataset_id, depth_min_m, depth_max_m, ST_AsGeoJSON(geom, 5) AS geometry
             FROM waterbody_depth_layers WHERE waterbody_id = ? ORDER BY depth_min_m, dataset_id',
            [$id],
        ) as $row) {
            if (! $row instanceof stdClass || ! is_string($row->geometry) || ! is_string($row->dataset_id)) {
                throw new UnexpectedValueException('Depth layer row expected.');
            }
            /** @var array<string, mixed> $geometry */
            $geometry = json_decode($row->geometry, true, 512, JSON_THROW_ON_ERROR);
            $zones[] = [
                'dataset' => $row->dataset_id,
                'depth_min_m' => self::number($row->depth_min_m),
                'depth_max_m' => self::number($row->depth_max_m),
                'geometry' => $geometry,
            ];
            $datasetIds[$row->dataset_id] = true;
        }
        $datasets = [];
        if ($datasetIds !== []) {
            $placeholders = implode(',', array_fill(0, count($datasetIds), '?'));
            foreach ($this->db->select(
                "SELECT id, provider, title, licence, attribution, to_char(data_date, 'YYYY-MM-DD') AS data_date, scale, quality,
                    vertical_reference FROM bathymetry_datasets WHERE id IN ({$placeholders}) ORDER BY id",
                array_keys($datasetIds),
            ) as $row) {
                if (! $row instanceof stdClass) {
                    continue;
                }
                $datasets[] = [
                    'id' => self::text($row->id),
                    'provider' => self::text($row->provider),
                    'title' => self::text($row->title),
                    'licence' => self::text($row->licence),
                    'attribution' => self::text($row->attribution),
                    'data_date' => is_string($row->data_date) ? $row->data_date : null,
                    'scale' => is_string($row->scale) ? $row->scale : null,
                    'quality' => self::text($row->quality),
                    'vertical_reference' => self::text($row->vertical_reference),
                ];
            }
        }
        $status = is_string($waterbody->depth_avg_status) ? $waterbody->depth_avg_status : null;

        return new WaterbodyDepths(
            self::text($waterbody->id),
            DepthMode::determine($zones !== [], $status),
            is_numeric($waterbody->depth_avg_m) ? (float) $waterbody->depth_avg_m : null,
            $status,
            self::text($waterbody->source),
            $datasets,
            $zones,
        );
    }

    private static function text(mixed $value): string
    {
        return is_string($value) ? $value : throw new UnexpectedValueException('Text column expected.');
    }

    private static function number(mixed $value): float
    {
        return is_numeric($value) ? (float) $value : throw new UnexpectedValueException('Numeric column expected.');
    }
}
