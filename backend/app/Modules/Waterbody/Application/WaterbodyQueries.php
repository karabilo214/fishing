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
    private const string LOCALIZED_NAMES = <<<'SQL'
        , COALESCE((SELECT jsonb_object_agg(t.language,jsonb_build_object('name',t.name,'source',jsonb_build_object('id',t.dataset_id,'record',t.source_ref,'licence',t.licence,'attribution',t.attribution)))
          FROM (SELECT DISTINCT ON (a.language) a.* FROM waterbody_localized_names a WHERE a.waterbody_id=w.id ORDER BY a.language,a.priority,a.dataset_id,a.source_ref) t),'{}'::jsonb)::text AS localized_names
        SQL;

    /** The outline source's own name wins; another source only fills a missing one. */
    private const string COLUMNS = 'w.id, w.source, w.source_id, COALESCE(w.name, n.name) AS name,
        CASE WHEN w.name IS NOT NULL THEN w.source ELSE n.dataset_id END AS name_source, w.country_code, w.kind, w.area_m2,
        w.shore_length_m, w.volume_m3, w.volume_status, w.depth_avg_m, w.depth_avg_status, w.elevation_m,
        ST_Y(w.centroid) AS centroid_lat, ST_X(w.centroid) AS centroid_lon,
        img.kind AS image_kind, img.sha256 AS image_sha256, img.width AS image_width, img.height AS image_height,
        img.source AS image_source, img.author AS image_author, img.licence AS image_licence,
        img.licence_url AS image_licence_url, img.attribution AS image_attribution, img.captured_on AS image_captured_on' . self::LOCALIZED_NAMES;

    /** The picture shown for a waterbody: a real photo before a satellite view. */
    public const string IMAGES = "LEFT JOIN LATERAL (SELECT i.* FROM waterbody_images i WHERE i.waterbody_id = w.id
        ORDER BY CASE i.kind WHEN 'photo' THEN 0 ELSE 1 END LIMIT 1) img ON true";

    /**
     * A light outline for drawing a silhouette (about a hundred vertices; small islands may vanish).
     * Coordinates in degrees, 5 decimals.
     */
    private const string OUTLINE_PREVIEW = 'ST_AsGeoJSON(ST_Multi(ST_Simplify(shape.geom,
        GREATEST(ST_XMax(shape.geom) - ST_XMin(shape.geom), ST_YMax(shape.geom) - ST_YMin(shape.geom)) / 80)), 5) AS outline_preview';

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
            'SELECT * FROM (SELECT ' . self::COLUMNS . ', d.distance_m, ' . self::OUTLINE_PREVIEW . ',
                CASE WHEN w.kind = \'river\' AND d.distance_m <= 10 THEN 0 ELSE d.distance_m END AS selection_distance_m,
                CASE WHEN w.kind != \'river\' THEN 2 WHEN w.geom IS NULL THEN 1 ELSE 0 END AS selection_priority,
                row_number() OVER (PARTITION BY COALESCE(w.source || chr(47) || w.river_group, w.id::text)
                    ORDER BY CASE WHEN w.kind = \'river\' AND d.distance_m <= 10 THEN 0 ELSE d.distance_m END,
                        CASE WHEN w.kind != \'river\' THEN 2 WHEN w.geom IS NULL THEN 1 ELSE 0 END,
                        w.area_m2 DESC NULLS LAST, w.id) AS section_rank
             FROM waterbodies w
             CROSS JOIN LATERAL (SELECT COALESCE(w.geom,w.river_centerline) AS geom) shape ' . self::NAMES . ' ' . self::IMAGES . '
             CROSS JOIN LATERAL (SELECT ST_Distance(shape.geom::geography, ST_SetSRID(ST_MakePoint(?, ?), 4326)::geography) AS distance_m) d
             CROSS JOIN (SELECT ST_MakeEnvelope(?, ?, ?, ?, 4326) AS geom) box
             WHERE (w.geom && box.geom OR w.river_centerline && box.geom) AND d.distance_m <= ?) candidates
             WHERE section_rank = 1 ORDER BY selection_distance_m, selection_priority, area_m2 DESC NULLS LAST, id LIMIT ?',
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
            'SELECT ' . self::COLUMNS . ', ST_AsGeoJSON(ST_Multi(ST_SimplifyPreserveTopology(shape.geom, ?)), 6) AS geometry,
                CASE WHEN w.source = \'hydrolakes-v10\' AND w.kind IN (\'lake\', \'reservoir\', \'regulated_lake\')
                    AND w.geom IS NOT NULL AND NOT ST_IsEmpty(w.geom) AND ST_IsValid(w.geom)
                    AND ST_Covers(ST_MakeEnvelope(-180, -90, 180, 90, 4326), w.geom)
                    THEN ST_AsGeoJSON(w.geom, 9, 0) END AS auto_boundary_geometry_json, ' . self::OUTLINE_PREVIEW . '
             FROM waterbodies w CROSS JOIN LATERAL (SELECT COALESCE(w.geom,w.river_centerline) AS geom) shape ' . self::NAMES . ' ' . self::IMAGES . ' WHERE w.id = ?',
            [$simplifyTolerance, $id],
        );

        return $row instanceof stdClass ? WaterbodyView::fromRow($row) : null;
    }

    /** Where the stored picture of a kind is, or null. */
    public function imagePath(string $id, string $kind): ?string
    {
        $path = $this->db->table('waterbody_images')->where('waterbody_id', $id)->where('kind', $kind)->value('path');

        return is_string($path) ? $path : null;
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
