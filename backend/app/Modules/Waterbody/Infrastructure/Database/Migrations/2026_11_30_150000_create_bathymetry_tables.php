<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement(<<<'SQL'
            CREATE TABLE bathymetry_datasets (
                id varchar(64) PRIMARY KEY,
                provider varchar(255) NOT NULL,
                title varchar(255) NOT NULL,
                kind varchar(32) NOT NULL,
                mode char(1) NOT NULL CHECK (mode IN ('A', 'B', 'C')),
                licence varchar(64) NOT NULL,
                attribution varchar(255) NOT NULL,
                source_srid integer NOT NULL,
                data_date date NULL,
                scale varchar(32) NULL,
                quality varchar(32) NOT NULL,
                vertical_reference varchar(255) NOT NULL,
                input_sha256 char(64) NOT NULL,
                file_sha256 char(64) NOT NULL,
                imported_at timestamptz NOT NULL
            )
            SQL);
        // Raw measured zones exactly as published (one row per source polygon).
        DB::statement(<<<'SQL'
            CREATE TABLE waterbody_depth_zones (
                id bigserial PRIMARY KEY,
                dataset_id varchar(64) NOT NULL REFERENCES bathymetry_datasets (id) ON DELETE CASCADE,
                source_id varchar(64) NOT NULL,
                lake_ref varchar(32) NULL,
                survey_ref varchar(32) NULL,
                waterbody_id uuid NULL REFERENCES waterbodies (id) ON DELETE SET NULL,
                depth_min_m double precision NOT NULL,
                depth_max_m double precision NOT NULL,
                geom geometry(MultiPolygon, 4326) NOT NULL,
                CONSTRAINT waterbody_depth_zones_source_unique UNIQUE (dataset_id, source_id),
                CONSTRAINT waterbody_depth_zones_range CHECK (depth_min_m >= 0 AND depth_max_m > depth_min_m)
            )
            SQL);
        DB::statement('CREATE INDEX waterbody_depth_zones_geom_gist ON waterbody_depth_zones USING gist (geom)');
        DB::statement('CREATE INDEX waterbody_depth_zones_waterbody ON waterbody_depth_zones (waterbody_id)');
        DB::statement('CREATE INDEX waterbody_depth_zones_lake ON waterbody_depth_zones (dataset_id, lake_ref)');
        // Display layer: zones of one class dissolved per waterbody and lightly simplified.
        DB::statement(<<<'SQL'
            CREATE TABLE waterbody_depth_layers (
                waterbody_id uuid NOT NULL REFERENCES waterbodies (id) ON DELETE CASCADE,
                dataset_id varchar(64) NOT NULL REFERENCES bathymetry_datasets (id) ON DELETE CASCADE,
                depth_min_m double precision NOT NULL,
                depth_max_m double precision NOT NULL,
                geom geometry(MultiPolygon, 4326) NOT NULL,
                PRIMARY KEY (waterbody_id, dataset_id, depth_min_m, depth_max_m)
            )
            SQL);
    }

    public function down(): void
    {
        DB::statement('DROP TABLE IF EXISTS waterbody_depth_layers');
        DB::statement('DROP TABLE IF EXISTS waterbody_depth_zones');
        DB::statement('DROP TABLE IF EXISTS bathymetry_datasets');
    }
};
