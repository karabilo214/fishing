<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('ai_budget_control', function (Blueprint $table): void {
            $table->integer('id')->primary();
            $table->boolean('stopped')->default(false);
            $table->char('currency', 3)->nullable();
            $table->string('reason', 32)->nullable();
            $table->timestampTz('changed_at');
        });
        DB::table('ai_budget_control')->insert(['id' => 1, 'stopped' => false, 'changed_at' => now()]);
        Schema::create('ai_budget_reservations', function (Blueprint $table): void {
            // Deliberately no owner, operation, request or call identifiers / foreign keys.
            $table->uuid('id')->primary();
            $table->char('currency', 3);
            $table->decimal('ceiling', 48, 24);
            $table->decimal('charged', 48, 24);
            $table->string('estimate_version', 64);
            $table->string('state', 16)->default('held');
            $table->timestampTz('reserved_at')->index();
            $table->timestampTz('settled_at')->nullable();
        });
        Schema::create('ai_budget_events', function (Blueprint $table): void {
            $table->bigIncrements('id');
            $table->string('event', 32);
            $table->timestampTz('created_at');
        });
        DB::unprepared(<<<'SQL'
            CREATE OR REPLACE FUNCTION protect_ai_budget_event() RETURNS trigger LANGUAGE plpgsql AS $$
            BEGIN
                RAISE EXCEPTION 'AI budget events are append only';
            END $$;
            CREATE TRIGGER ai_budget_event_guard BEFORE UPDATE OR DELETE ON ai_budget_events
                FOR EACH ROW EXECUTE FUNCTION protect_ai_budget_event();
            CREATE OR REPLACE FUNCTION protect_ai_budget_reservation() RETURNS trigger LANGUAGE plpgsql AS $$
            BEGIN
                IF TG_OP = 'DELETE' THEN
                    RAISE EXCEPTION 'AI budget history cannot be deleted';
                END IF;
                IF ROW(NEW.id, NEW.currency, NEW.ceiling, NEW.estimate_version, NEW.reserved_at)
                    IS DISTINCT FROM ROW(OLD.id, OLD.currency, OLD.ceiling, OLD.estimate_version, OLD.reserved_at)
                    OR OLD.state <> 'held' OR NEW.state NOT IN ('settled', 'uncertain') THEN
                    RAISE EXCEPTION 'AI budget reservation is immutable after settlement';
                END IF;
                RETURN NEW;
            END $$;
            CREATE TRIGGER ai_budget_reservation_guard BEFORE UPDATE OR DELETE ON ai_budget_reservations
                FOR EACH ROW EXECUTE FUNCTION protect_ai_budget_reservation();
            SQL);
        DB::statement("ALTER TABLE ai_budget_reservations ADD CONSTRAINT ai_budget_valid CHECK (ceiling > 0 AND charged >= 0 AND currency ~ '^[A-Z]{3}$' AND state IN ('held', 'settled', 'uncertain'))");
    }

    public function down(): void
    {
        Schema::dropIfExists('ai_budget_events');
        Schema::dropIfExists('ai_budget_reservations');
        DB::statement('DROP FUNCTION IF EXISTS protect_ai_budget_reservation()');
        DB::statement('DROP FUNCTION IF EXISTS protect_ai_budget_event()');
        Schema::dropIfExists('ai_budget_control');
    }
};
