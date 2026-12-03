<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

/**
 * Fused nearshore depth grids (ADR-0062): Sentinel-2, ICESat-2, measured maps and model
 * priors combined per 10 m cell. Separate from measured zones and model rasters: the grid
 * has no A/B/C mode, and its per-cell provenance is internal (never sent to the app).
 */
return new class extends Migration {
    public function up(): void
    {
        DB::statement('CREATE EXTENSION IF NOT EXISTS postgis_raster');
        DB::statement(<<<'SQL'
            CREATE TABLE depth_grid_builds (
                id varchar(64) PRIMARY KEY,
                algorithm_version varchar(64) NOT NULL,
                parameters_sha256 char(64) NOT NULL,
                input_sha256 char(64) NOT NULL,
                file_sha256 char(64) NOT NULL,
                attribution text NOT NULL,
                licence varchar(255) NOT NULL,
                header jsonb NOT NULL,
                built_at timestamptz NOT NULL,
                imported_at timestamptz NOT NULL
            )
            SQL);
        DB::statement(<<<'SQL'
            CREATE TABLE waterbody_depth_grids (
                build_id varchar(64) NOT NULL REFERENCES depth_grid_builds (id) ON DELETE CASCADE,
                waterbody_id uuid NOT NULL REFERENCES waterbodies (id) ON DELETE CASCADE,
                part integer NOT NULL CHECK (part >= 0),
                source_sha256 char(64) NOT NULL,
                image_dates jsonb NOT NULL,
                sources jsonb NOT NULL,
                processing jsonb NOT NULL,
                rast raster NOT NULL,
                imported_at timestamptz NOT NULL,
                PRIMARY KEY (build_id, waterbody_id, part),
                CHECK (ST_SRID(rast) = 4326 AND ST_NumBands(rast) = 4),
                CHECK (ST_Width(rast) <= 256 AND ST_Height(rast) <= 256)
            )
            SQL);
        DB::statement('CREATE INDEX depth_grids_waterbody ON waterbody_depth_grids (waterbody_id)');
        DB::statement('CREATE INDEX depth_grids_footprint ON waterbody_depth_grids USING gist (ST_ConvexHull(rast))');

        $now = now();
        DB::table('data_providers')->insertOrIgnore([
            'id' => 'fused-nearshore-v1', 'name' => 'Fused nearshore depth grid', 'kind' => 'bathymetry',
            'licence' => 'mixed; see attribution per build',
            'attribution' => 'Contains modified Copernicus Sentinel data; NASA ICESat-2; depth map sources per build',
            'terms_url' => 'https://sentinels.copernicus.eu/documents/247904/690755/Sentinel_Data_Legal_Notice',
            'priority' => 10, 'commercial_use' => true, 'cost_model' => 'free',
            'capabilities' => '["nearshore_depth_grid","depth_ranges","deeper_than_limit"]',
            'resolution' => '10 m cells in the nearshore strip of lakes and rivers',
            'cost_note' => 'Imported local grids built by tools/geodata; no live requests.',
            'created_at' => $now, 'updated_at' => $now,
        ]);
    }

    public function down(): void
    {
        DB::table('data_providers')->where('id', 'fused-nearshore-v1')->delete();
        DB::statement('DROP TABLE IF EXISTS waterbody_depth_grids');
        DB::statement('DROP TABLE IF EXISTS depth_grid_builds');
        // The raster extension may serve other tables; never remove it on rollback.
    }
};
