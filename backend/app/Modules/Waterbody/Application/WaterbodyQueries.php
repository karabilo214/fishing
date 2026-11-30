<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use Illuminate\Database\ConnectionInterface;
use stdClass;

/** Read side for waterbody search. Distances are geodesic metres to the shoreline. */
final readonly class WaterbodyQueries
{
    private const string COLUMNS = 'id, source, source_id, name, country_code, country_name, kind, area_m2, shore_length_m,
        volume_m3, volume_status, depth_avg_m, depth_avg_status, elevation_m,
        ST_Y(centroid) AS centroid_lat, ST_X(centroid) AS centroid_lon';

    public function __construct(private ConnectionInterface $db) {}

    /** @return list<WaterbodyView> */
    public function nearby(float $latitude, float $longitude, float $radiusM, int $limit): array
    {
        // Bounding-box prefilter in degrees (uses the GiST index), then exact geodesic distance.
        $latDelta = $radiusM / 111_320.0;
        $lonDelta = $radiusM / (111_320.0 * max(cos(deg2rad($latitude)), 0.01));

        $rows = $this->db->select(
            'SELECT ' . self::COLUMNS . ', d.distance_m FROM waterbodies w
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
            'SELECT ' . self::COLUMNS . ', ST_AsGeoJSON(ST_Multi(ST_SimplifyPreserveTopology(geom, ?)), 6) AS geometry FROM waterbodies WHERE id = ?',
            [$simplifyTolerance, $id],
        );

        return $row instanceof stdClass ? WaterbodyView::fromRow($row) : null;
    }
}
