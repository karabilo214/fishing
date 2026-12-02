<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement(<<<'SQL'
            CREATE TABLE daily_recommendation_inputs (
                operation_id uuid PRIMARY KEY,
                user_id uuid NOT NULL,
                input_json text NOT NULL,
                generated boolean NOT NULL DEFAULT false,
                created_at timestamptz NOT NULL,
                FOREIGN KEY (operation_id, user_id) REFERENCES operations(id, user_id) ON DELETE CASCADE
            )
            SQL);
    }

    public function down(): void
    {
        DB::statement('DROP TABLE daily_recommendation_inputs');
    }
};
