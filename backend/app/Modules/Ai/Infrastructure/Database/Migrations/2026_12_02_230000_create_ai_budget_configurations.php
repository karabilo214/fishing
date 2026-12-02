<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::table('ai_budget_control', function (Blueprint $table): void {
            $table->integer('budget_version')->default(0);
            $table->integer('control_version')->default(0);
        });
        Schema::create('ai_budget_configurations', function (Blueprint $table): void {
            $table->integer('version')->primary();
            $table->jsonb('settings');
            $table->timestampTz('created_at');
        });
        DB::unprepared(<<<'SQL'
            CREATE OR REPLACE FUNCTION ai_budget_configuration_immutable() RETURNS trigger LANGUAGE plpgsql AS $$
            BEGIN
                RAISE EXCEPTION 'AI budget configurations are append only';
            END $$;
            CREATE TRIGGER ai_budget_configuration_guard BEFORE UPDATE OR DELETE ON ai_budget_configurations
                FOR EACH ROW EXECUTE FUNCTION ai_budget_configuration_immutable();
            SQL);
    }

    public function down(): void
    {
        Schema::dropIfExists('ai_budget_configurations');
        DB::statement('DROP FUNCTION ai_budget_configuration_immutable()');
        Schema::table('ai_budget_control', function (Blueprint $table): void {
            $table->dropColumn(['budget_version', 'control_version']);
        });
    }
};
