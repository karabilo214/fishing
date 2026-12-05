<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement('ALTER TABLE waterbody_depth_grids ADD COLUMN tile_key varchar(11)');
        DB::statement('CREATE INDEX depth_grid_public_tiles ON waterbody_depth_grids (waterbody_id, tile_key) WHERE tile_key IS NOT NULL');
        DB::statement(<<<'SQL'
            CREATE TABLE depth_tile_requests (
                waterbody_id uuid NOT NULL REFERENCES waterbodies (id) ON DELETE CASCADE,
                tile_key varchar(11) NOT NULL,
                bounds geometry(Polygon, 4326) NOT NULL,
                status varchar(16) NOT NULL CHECK (status IN ('queued', 'running', 'computed', 'done', 'unavailable', 'failed')),
                attempts integer NOT NULL DEFAULT 0,
                requested_at timestamptz NOT NULL,
                started_at timestamptz,
                finished_at timestamptz,
                next_attempt_at timestamptz,
                result text,
                result_sha256 char(64),
                error varchar(500),
                PRIMARY KEY (waterbody_id, tile_key)
            )
            SQL);
        DB::statement("CREATE INDEX depth_tile_queue ON depth_tile_requests (requested_at) WHERE status = 'queued'");
        DB::statement("CREATE INDEX depth_tile_computed ON depth_tile_requests (finished_at) WHERE status = 'computed'");
    }

    public function down(): void
    {
        DB::statement('DROP TABLE depth_tile_requests');
        DB::statement('DELETE FROM waterbody_depth_grids WHERE tile_key IS NOT NULL');
        DB::statement('ALTER TABLE waterbody_depth_grids DROP COLUMN tile_key');
    }
};
