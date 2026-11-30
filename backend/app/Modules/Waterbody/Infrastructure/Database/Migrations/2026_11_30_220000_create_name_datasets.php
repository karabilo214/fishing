<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        // Name sets that are not depth surveys, e.g. OSM regions (ADR-0017).
        DB::statement(<<<'SQL'
            CREATE TABLE name_datasets (
                id varchar(64) PRIMARY KEY,
                provider varchar(255) NOT NULL,
                title varchar(255) NOT NULL,
                licence varchar(64) NOT NULL,
                attribution varchar(255) NOT NULL,
                region varchar(128) NULL,
                data_date date NULL,
                input_sha256 char(64) NOT NULL,
                file_sha256 char(64) NOT NULL,
                imported_at timestamptz NOT NULL
            )
            SQL);
        // Several sources may name one waterbody; the lowest priority number wins
        // (the outline source's own name always comes first, outside this table).
        DB::statement('ALTER TABLE waterbody_names DROP CONSTRAINT waterbody_names_dataset_id_fkey');
        DB::statement('ALTER TABLE waterbody_names DROP CONSTRAINT waterbody_names_pkey');
        DB::statement('ALTER TABLE waterbody_names ADD PRIMARY KEY (waterbody_id, dataset_id)');
        DB::statement('ALTER TABLE waterbody_names ADD COLUMN priority smallint NOT NULL DEFAULT 10');
        DB::statement('ALTER TABLE waterbody_names ADD COLUMN source_ref varchar(32) NULL');
        DB::statement('CREATE INDEX waterbody_names_choice ON waterbody_names (waterbody_id, priority, dataset_id)');
    }

    public function down(): void
    {
        DB::statement('DROP INDEX IF EXISTS waterbody_names_choice');
        DB::statement('DELETE FROM waterbody_names WHERE dataset_id NOT IN (SELECT id FROM bathymetry_datasets)');
        DB::statement('ALTER TABLE waterbody_names DROP COLUMN source_ref, DROP COLUMN priority');
        DB::statement('ALTER TABLE waterbody_names DROP CONSTRAINT waterbody_names_pkey');
        DB::statement('ALTER TABLE waterbody_names ADD PRIMARY KEY (waterbody_id)');
        DB::statement('ALTER TABLE waterbody_names ADD CONSTRAINT waterbody_names_dataset_id_fkey
            FOREIGN KEY (dataset_id) REFERENCES bathymetry_datasets (id) ON DELETE CASCADE');
        DB::statement('DROP TABLE IF EXISTS name_datasets');
    }
};
