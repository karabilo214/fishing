<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement(<<<'SQL'
            CREATE TABLE bathymetry_raster_imports (
                dataset_id varchar(64) NOT NULL REFERENCES bathymetry_datasets (id) ON DELETE CASCADE,
                file_sha256 char(64) NOT NULL,
                input_sha256 char(64) NOT NULL,
                append_mode boolean NOT NULL,
                input_records integer NULL,
                result_waterbodies integer NOT NULL,
                result_tiles bigint NOT NULL,
                run_id char(32) NULL,
                imported_at timestamptz NOT NULL,
                PRIMARY KEY (dataset_id, file_sha256)
            )
            SQL);
        // Older imports used a single file; keep its pin before later regional appends.
        DB::statement(<<<'SQL'
            INSERT INTO bathymetry_raster_imports (dataset_id, file_sha256, input_sha256, append_mode,
                input_records, result_waterbodies, result_tiles, imported_at)
            SELECT d.id, d.file_sha256, d.input_sha256, false, NULL,
                count(DISTINCT r.waterbody_id), count(*), d.imported_at
            FROM bathymetry_datasets d JOIN waterbody_bathymetry_rasters r ON r.dataset_id = d.id
            GROUP BY d.id
            SQL);
    }

    public function down(): void
    {
        DB::statement('DROP TABLE IF EXISTS bathymetry_raster_imports');
    }
};
