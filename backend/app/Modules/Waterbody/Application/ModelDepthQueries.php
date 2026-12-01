<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Shared\Contracts\Providers\ImportedDatasetAccess;
use Illuminate\Database\ConnectionInterface;
use stdClass;

final readonly class ModelDepthQueries
{
    public function __construct(private ConnectionInterface $db, private ImportedDatasetAccess $access) {}

    public function sample(string $waterbody, float $lat, float $lon): ?ModelDepthSample
    {
        $lake = $this->db->selectOne('SELECT ST_Covers(geom, ST_SetSRID(ST_Point(?, ?), 4326)) AS inside FROM waterbodies WHERE id = ?', [$lon, $lat, $waterbody]);
        if (! $lake instanceof stdClass) {
            return null;
        }
        if (! $lake->inside) {
            return new ModelDepthSample($waterbody, 'outside_waterbody');
        }
        if (! $this->access->allows('globathy-v1')) {
            return new ModelDepthSample($waterbody, 'provider_disabled');
        }
        $row = $this->db->selectOne(<<<'SQL'
            WITH p AS (SELECT ST_SetSRID(ST_Point(?, ?), 4326) AS geom)
            SELECT r.dataset_id, r.processing->>'resampling' AS resampling, d.attribution, d.licence, d.vertical_reference,
                ST_Value(r.rast, 1, p.geom, true) AS depth_m,
                ST_Distance(p.geom::geography, ST_Translate(p.geom, abs(ST_ScaleX(r.rast)), 0)::geography) AS cell_width_m,
                ST_Distance(p.geom::geography, ST_Translate(p.geom, 0, abs(ST_ScaleY(r.rast)))::geography) AS cell_height_m
            FROM p CROSS JOIN waterbody_bathymetry_rasters r JOIN bathymetry_datasets d ON d.id = r.dataset_id
            WHERE r.waterbody_id = ? AND d.kind = 'modelled_bathymetry_raster' AND d.mode = 'C'
                AND ST_ConvexHull(r.rast) && p.geom AND ST_Intersects(r.rast, p.geom)
                AND ST_Value(r.rast, 1, p.geom, true) IS NOT NULL
            ORDER BY r.dataset_id, r.tile_number LIMIT 1
            SQL, [$lon, $lat, $waterbody]);
        if (! $row instanceof stdClass || ! is_numeric($row->depth_m)) {
            return new ModelDepthSample($waterbody, 'no_data');
        }

        return new ModelDepthSample(
            $waterbody,
            'modelled',
            (float) $row->depth_m,
            is_string($row->dataset_id) ? $row->dataset_id : null,
            is_string($row->attribution) ? $row->attribution : null,
            is_string($row->licence) ? $row->licence : null,
            is_string($row->vertical_reference) ? $row->vertical_reference : null,
            is_numeric($row->cell_width_m) ? (float) $row->cell_width_m : null,
            is_numeric($row->cell_height_m) ? (float) $row->cell_height_m : null,
            is_string($row->resampling) ? $row->resampling : null,
        );
    }
}
