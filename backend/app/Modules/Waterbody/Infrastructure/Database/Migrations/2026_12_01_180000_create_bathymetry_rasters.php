<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement('CREATE EXTENSION IF NOT EXISTS postgis_raster');
        DB::statement(<<<'SQL'
            CREATE TABLE waterbody_bathymetry_rasters (
                dataset_id varchar(64) NOT NULL REFERENCES bathymetry_datasets (id) ON DELETE CASCADE,
                waterbody_id uuid NOT NULL REFERENCES waterbodies (id) ON DELETE CASCADE,
                source_id varchar(64) NOT NULL,
                tile_number bigint NOT NULL,
                source_sha256 char(64) NOT NULL,
                processing jsonb NOT NULL,
                rast raster NOT NULL,
                PRIMARY KEY (dataset_id, waterbody_id, tile_number),
                CHECK (ST_SRID(rast) = 4326 AND ST_NumBands(rast) = 1),
                CHECK (ST_Width(rast) <= 256 AND ST_Height(rast) <= 256)
            )
            SQL);
        DB::statement('CREATE INDEX bathymetry_rasters_waterbody ON waterbody_bathymetry_rasters (waterbody_id)');
        DB::statement('CREATE INDEX bathymetry_rasters_footprint ON waterbody_bathymetry_rasters USING gist (ST_ConvexHull(rast))');
    }

    public function down(): void
    {
        DB::statement('DROP TABLE IF EXISTS waterbody_bathymetry_rasters');
        // The extension may serve other tables; never remove it on rollback.
    }
};
