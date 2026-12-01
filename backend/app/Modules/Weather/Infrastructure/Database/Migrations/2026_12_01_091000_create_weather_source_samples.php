<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        // Original provider values (spec §4), kept to measure disagreement and, later, accuracy.
        // The cell is 0.1° (~10 km) and nothing links a row to a user.
        DB::statement(
            'CREATE TABLE weather_source_samples (
                provider_id varchar(64) NOT NULL,
                cell varchar(16) NOT NULL,
                valid_time timestamptz NOT NULL,
                issued_at timestamptz NOT NULL,
                lead_hours smallint NOT NULL,
                "values" jsonb NOT NULL,
                rejected smallint NOT NULL DEFAULT 0,
                created_at timestamptz NOT NULL DEFAULT now(),
                PRIMARY KEY (provider_id, cell, valid_time, issued_at)
            )',
        );
        DB::statement('CREATE INDEX weather_source_samples_valid_time ON weather_source_samples (valid_time)');
        DB::statement('CREATE INDEX weather_source_samples_cell_time ON weather_source_samples (cell, valid_time)');
    }

    public function down(): void
    {
        DB::statement('DROP TABLE IF EXISTS weather_source_samples');
    }
};
