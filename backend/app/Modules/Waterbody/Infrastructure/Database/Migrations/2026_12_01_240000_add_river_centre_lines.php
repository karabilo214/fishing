<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement('ALTER TABLE waterbodies ALTER COLUMN geom DROP NOT NULL, ALTER COLUMN area_m2 DROP NOT NULL');
        DB::statement('ALTER TABLE waterbodies ADD COLUMN river_centerline geometry(MultiLineString,4326) NULL, ADD COLUMN river_group varchar(64) NULL');
        DB::statement(<<<'SQL'
            ALTER TABLE waterbodies ADD CONSTRAINT waterbodies_geometry_scope CHECK (
                (geom IS NOT NULL AND river_centerline IS NULL AND area_m2 IS NOT NULL)
                OR (kind = 'river' AND geom IS NULL AND river_centerline IS NOT NULL AND area_m2 IS NULL)
            )
            SQL);
        DB::statement('CREATE INDEX waterbodies_river_centerline_gist ON waterbodies USING gist (river_centerline) WHERE river_centerline IS NOT NULL');
        DB::table('data_providers')->where('id', 'osm-rivers')->update([
            'capabilities' => '["river_surface_polygons","river_centerlines"]',
            'resolution' => 'Mapped surfaces or centre lines; coverage varies',
        ]);
    }

    public function down(): void
    {
        if (DB::table('waterbodies')->whereNotNull('river_centerline')->exists()) {
            throw new RuntimeException('Remove imported river centre lines before rolling back.');
        }
        DB::statement('ALTER TABLE waterbodies DROP CONSTRAINT waterbodies_geometry_scope');
        DB::statement('DROP INDEX waterbodies_river_centerline_gist');
        DB::statement('ALTER TABLE waterbodies DROP COLUMN river_centerline, DROP COLUMN river_group');
        DB::statement('ALTER TABLE waterbodies ALTER COLUMN geom SET NOT NULL, ALTER COLUMN area_m2 SET NOT NULL');
        DB::table('data_providers')->where('id', 'osm-rivers')->update([
            'capabilities' => '["river_surface_polygons"]',
        ]);
    }
};
