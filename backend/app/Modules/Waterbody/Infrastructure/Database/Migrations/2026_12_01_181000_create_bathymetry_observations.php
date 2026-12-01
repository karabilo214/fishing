<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement(<<<'SQL'
            CREATE TABLE bathymetry_surveys (
                dataset_id varchar(64) NOT NULL REFERENCES bathymetry_datasets (id) ON DELETE CASCADE,
                lake_ref varchar(32) NOT NULL,
                waterbody_id uuid NULL REFERENCES waterbodies (id) ON DELETE SET NULL,
                review_status varchar(16) NOT NULL CHECK (review_status IN ('published', 'quarantined')),
                metadata jsonb NOT NULL,
                geom geometry(MultiPolygon, 4326) NOT NULL,
                PRIMARY KEY (dataset_id, lake_ref)
            )
            SQL);
        DB::statement('CREATE INDEX bathymetry_surveys_geom ON bathymetry_surveys USING gist (geom)');
        DB::statement(<<<'SQL'
            CREATE TABLE bathymetry_observations (
                dataset_id varchar(64) NOT NULL REFERENCES bathymetry_datasets (id) ON DELETE CASCADE,
                source_id varchar(64) NOT NULL,
                lake_ref varchar(32) NULL,
                waterbody_id uuid NULL REFERENCES waterbodies (id) ON DELETE SET NULL,
                source_value_m double precision NULL,
                depth_m double precision NULL CHECK (depth_m >= 0 AND depth_m < 'Infinity'::float8),
                review_status varchar(16) NOT NULL CHECK (review_status IN ('published', 'quarantined')),
                metadata jsonb NOT NULL,
                geom geometry(Geometry, 4326) NOT NULL,
                PRIMARY KEY (dataset_id, source_id),
                CHECK (ST_GeometryType(geom) IN ('ST_Point', 'ST_LineString', 'ST_MultiLineString')),
                CHECK (review_status != 'quarantined' OR depth_m IS NULL)
            )
            SQL);
        DB::statement('CREATE INDEX bathymetry_observations_geom ON bathymetry_observations USING gist (geom)');
        DB::statement('CREATE INDEX bathymetry_observations_waterbody ON bathymetry_observations (waterbody_id)');
        DB::statement('CREATE INDEX bathymetry_observations_lake ON bathymetry_observations (dataset_id, lake_ref)');
    }

    public function down(): void
    {
        DB::statement('DROP TABLE IF EXISTS bathymetry_observations');
        DB::statement('DROP TABLE IF EXISTS bathymetry_surveys');
    }
};
