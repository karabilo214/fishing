<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement('CREATE EXTENSION IF NOT EXISTS postgis');
        DB::statement(<<<'SQL'
            CREATE TABLE waterbodies (
                id uuid PRIMARY KEY,
                source varchar(32) NOT NULL,
                source_id varchar(64) NOT NULL,
                name varchar(255) NULL,
                country_code char(2) NULL,
                country_name varchar(64) NULL,
                kind varchar(16) NOT NULL,
                area_m2 double precision NOT NULL CHECK (area_m2 > 0),
                shore_length_m double precision NULL,
                volume_m3 double precision NULL,
                volume_status varchar(16) NULL,
                depth_avg_m double precision NULL,
                depth_avg_status varchar(16) NULL,
                elevation_m double precision NULL,
                geom geometry(MultiPolygon, 4326) NOT NULL,
                centroid geometry(Point, 4326) NOT NULL,
                created_at timestamptz NOT NULL,
                updated_at timestamptz NOT NULL,
                CONSTRAINT waterbodies_source_unique UNIQUE (source, source_id),
                CONSTRAINT waterbodies_depth_status CHECK ((depth_avg_m IS NULL) = (depth_avg_status IS NULL)),
                CONSTRAINT waterbodies_volume_status CHECK ((volume_m3 IS NULL) = (volume_status IS NULL))
            )
            SQL);
        DB::statement('CREATE INDEX waterbodies_geom_gist ON waterbodies USING gist (geom)');
        DB::statement('CREATE INDEX waterbodies_centroid_gist ON waterbodies USING gist (centroid)');
        DB::statement('CREATE INDEX waterbodies_country ON waterbodies (country_code)');
    }

    public function down(): void
    {
        DB::statement('DROP TABLE IF EXISTS waterbodies');
    }
};
