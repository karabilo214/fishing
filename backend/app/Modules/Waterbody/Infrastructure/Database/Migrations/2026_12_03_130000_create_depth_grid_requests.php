<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

/**
 * On-demand depth grid queue (docs/BATHYMETRY.md, "Расчёт по запросу"). The Python
 * depth-worker claims rows with FOR UPDATE SKIP LOCKED and writes the computed NDJSON
 * into `result`; the scheduler imports it with the regular DepthGridImporter checks.
 * Only waterbody ids are stored: nobody's position is needed to compute a lake.
 */
return new class extends Migration {
    public function up(): void
    {
        DB::statement(<<<'SQL'
            CREATE TABLE depth_grid_requests (
                waterbody_id uuid PRIMARY KEY REFERENCES waterbodies (id) ON DELETE CASCADE,
                status varchar(16) NOT NULL CHECK (status IN ('queued', 'running', 'computed', 'done', 'unavailable', 'failed')),
                priority smallint NOT NULL DEFAULT 0,
                attempts integer NOT NULL DEFAULT 0,
                requested_at timestamptz NOT NULL,
                started_at timestamptz NULL,
                finished_at timestamptz NULL,
                next_attempt_at timestamptz NULL,
                result text NULL,
                result_sha256 char(64) NULL,
                error varchar(500) NULL
            )
            SQL);
        DB::statement("CREATE INDEX depth_grid_requests_queue ON depth_grid_requests (priority DESC, requested_at) WHERE status = 'queued'");
        DB::statement("CREATE INDEX depth_grid_requests_computed ON depth_grid_requests (finished_at) WHERE status = 'computed'");
    }

    public function down(): void
    {
        DB::statement('DROP TABLE IF EXISTS depth_grid_requests');
    }
};
