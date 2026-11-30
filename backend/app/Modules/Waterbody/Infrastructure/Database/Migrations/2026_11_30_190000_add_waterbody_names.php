<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        // The lake's name as the depth survey gives it (cleaned of survey suffixes in tools/geodata).
        DB::statement('ALTER TABLE waterbody_depth_zones ADD COLUMN lake_name varchar(100) NULL');
        // Names from other sources for waterbodies the outline source leaves unnamed. Rebuilt
        // on every import of the source dataset; the waterbody's own name always wins.
        DB::statement(<<<'SQL'
            CREATE TABLE waterbody_names (
                waterbody_id uuid PRIMARY KEY REFERENCES waterbodies (id) ON DELETE CASCADE,
                dataset_id varchar(64) NOT NULL REFERENCES bathymetry_datasets (id) ON DELETE CASCADE,
                name varchar(100) NOT NULL CHECK (btrim(name) <> '')
            )
            SQL);
        DB::statement('CREATE INDEX waterbody_names_dataset ON waterbody_names (dataset_id)');
    }

    public function down(): void
    {
        DB::statement('DROP TABLE IF EXISTS waterbody_names');
        DB::statement('ALTER TABLE waterbody_depth_zones DROP COLUMN IF EXISTS lake_name');
    }
};
