<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Shared\Contracts\DataAdmin\DataInventory;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/** Imported waterbody data for the admin panel: outlines, names, depths, pictures. */
final readonly class WaterbodyInventory implements DataInventory
{
    public function __construct(private ConnectionInterface $db) {}

    public function inventory(): array
    {
        $totals = $this->one(
            "SELECT count(*) AS total,
                    count(*) FILTER (WHERE w.name IS NOT NULL) AS named_by_source,
                    count(*) FILTER (WHERE w.name IS NULL AND EXISTS (SELECT 1 FROM waterbody_names n WHERE n.waterbody_id = w.id)) AS named_by_datasets,
                    count(*) FILTER (WHERE EXISTS (SELECT 1 FROM waterbody_images i WHERE i.waterbody_id = w.id AND i.kind = 'photo')) AS with_photo,
                    count(*) FILTER (WHERE EXISTS (SELECT 1 FROM waterbody_images i WHERE i.waterbody_id = w.id)) AS with_picture,
                    count(*) FILTER (WHERE EXISTS (SELECT 1 FROM waterbody_depth_zones z WHERE z.waterbody_id = w.id)) AS with_measured_depths,
                    count(*) FILTER (WHERE EXISTS (SELECT 1 FROM bathymetry_observations o WHERE o.waterbody_id = w.id AND o.depth_m IS NOT NULL)) AS with_depth_observations,
                    count(*) FILTER (WHERE EXISTS (SELECT 1 FROM waterbody_bathymetry_rasters r WHERE r.waterbody_id = w.id)) AS with_modelled_depths
             FROM waterbodies w",
        );

        return [
            [
                'section' => 'waterbodies',
                'figures' => $totals,
                'datasets' => $this->all(
                    'SELECT source AS id, count(*) AS waterbodies, count(DISTINCT country_code) AS countries FROM waterbodies GROUP BY source ORDER BY source',
                ),
            ],
            [
                'section' => 'names',
                'figures' => $this->one('SELECT count(*) AS datasets, (SELECT count(*) FROM waterbody_names) AS names FROM name_datasets'),
                'datasets' => $this->all(
                    'SELECT d.id, d.provider, d.licence, d.region, d.data_date, d.imported_at, count(n.waterbody_id) AS names
                     FROM name_datasets d LEFT JOIN waterbody_names n ON n.dataset_id = d.id
                     GROUP BY d.id ORDER BY d.id',
                ),
            ],
            [
                'section' => 'bathymetry',
                'figures' => $this->one('SELECT count(*) AS datasets, (SELECT count(*) FROM waterbody_depth_zones) AS zones,
                    (SELECT count(*) FROM bathymetry_observations) AS observations,
                    (SELECT count(*) FROM waterbody_bathymetry_rasters) AS raster_tiles FROM bathymetry_datasets'),
                'datasets' => $this->all(
                    "WITH zones AS (
                        SELECT dataset_id, count(*) AS n FROM waterbody_depth_zones GROUP BY dataset_id
                     ), observations AS (
                        SELECT dataset_id, count(*) AS n, count(*) FILTER (WHERE review_status = 'quarantined') AS quarantined
                        FROM bathymetry_observations GROUP BY dataset_id
                     ), rasters AS (
                        SELECT dataset_id, count(*) AS n FROM waterbody_bathymetry_rasters GROUP BY dataset_id
                     ), coverage AS (
                        SELECT dataset_id, waterbody_id FROM waterbody_depth_zones WHERE waterbody_id IS NOT NULL
                        UNION SELECT dataset_id, waterbody_id FROM bathymetry_observations WHERE waterbody_id IS NOT NULL AND depth_m IS NOT NULL
                        UNION SELECT dataset_id, waterbody_id FROM waterbody_bathymetry_rasters
                     ), totals AS (
                        SELECT dataset_id, count(*) AS waterbodies FROM coverage GROUP BY dataset_id
                     )
                     SELECT d.id, d.provider, d.licence, d.mode, d.kind, d.data_date, d.imported_at,
                        coalesce(z.n, 0) AS zones, coalesce(o.n, 0) AS observations,
                        coalesce(o.quarantined, 0) AS quarantined, coalesce(r.n, 0) AS raster_tiles,
                        coalesce(t.waterbodies, 0) AS waterbodies
                     FROM bathymetry_datasets d LEFT JOIN zones z ON z.dataset_id = d.id
                        LEFT JOIN observations o ON o.dataset_id = d.id LEFT JOIN rasters r ON r.dataset_id = d.id
                        LEFT JOIN totals t ON t.dataset_id = d.id ORDER BY d.id",
                ),
            ],
            [
                'section' => 'images',
                'figures' => $this->one("SELECT count(*) FILTER (WHERE kind = 'photo') AS photos, count(*) FILTER (WHERE kind = 'satellite') AS satellite FROM waterbody_images"),
                'datasets' => $this->all(
                    'SELECT source AS id, kind, licence, count(*) AS pictures, max(created_at) AS imported_at
                     FROM waterbody_images GROUP BY source, kind, licence ORDER BY source, kind, count(*) DESC',
                ),
            ],
        ];
    }

    /** @return array<string, int|float|string|null> */
    private function one(string $sql): array
    {
        $row = $this->db->selectOne($sql);

        return $row instanceof stdClass ? self::plain($row) : [];
    }

    /** @return list<array<string, int|float|string|null>> */
    private function all(string $sql): array
    {
        $out = [];
        foreach ($this->db->select($sql) as $row) {
            if ($row instanceof stdClass) {
                $out[] = self::plain($row);
            }
        }

        return $out;
    }

    /** @return array<string, int|float|string|null> */
    private static function plain(stdClass $row): array
    {
        $out = [];
        foreach ((array) $row as $key => $value) {
            $out[(string) $key] = match (true) {
                is_int($value), is_float($value), $value === null => $value,
                is_numeric($value) && ! str_contains((string) $value, '-') => str_contains((string) $value, '.') ? (float) $value : (int) $value,
                default => is_scalar($value) ? (string) $value : null,
            };
        }

        return $out;
    }
}
