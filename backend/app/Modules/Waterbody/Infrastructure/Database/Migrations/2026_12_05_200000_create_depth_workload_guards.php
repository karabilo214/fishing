<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement(<<<'SQL'
            CREATE TABLE depth_daily_admissions (
                day date NOT NULL,
                actor_hash char(64) NOT NULL,
                admitted integer NOT NULL CHECK (admitted > 0),
                PRIMARY KEY (day, actor_hash)
            )
            SQL);
        DB::statement('CREATE TABLE depth_daily_starts (day date PRIMARY KEY, started integer NOT NULL CHECK (started > 0))');
        DB::statement(<<<'SQL'
            CREATE TABLE depth_provider_circuit (
                provider varchar(32) PRIMARY KEY,
                failures integer NOT NULL CHECK (failures > 0),
                first_failure_at timestamptz NOT NULL,
                open_until timestamptz
            )
            SQL);
    }

    public function down(): void
    {
        DB::statement('DROP TABLE depth_provider_circuit');
        DB::statement('DROP TABLE depth_daily_admissions');
        DB::statement('DROP TABLE depth_daily_starts');
    }
};
