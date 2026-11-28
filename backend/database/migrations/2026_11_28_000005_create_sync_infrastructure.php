<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/*
 * Synchronisation (spec §24, docs/OFFLINE_SYNC.md).
 *
 * sync_seq      global, monotonically increasing change sequence: the pull cursor.
 * sync_touch()  trigger function for synchronisable tables: on every insert/update assigns
 *               a new sync_seq and increments version, whatever code made the change.
 * sync_operations  results of pushed operations by op_id, for idempotent re-sends.
 */
return new class extends Migration {
    public function up(): void
    {
        DB::unprepared(<<<'SQL'
            CREATE SEQUENCE IF NOT EXISTS sync_seq;

            CREATE OR REPLACE FUNCTION sync_touch() RETURNS trigger AS $$
            BEGIN
                NEW.sync_seq := nextval('sync_seq');
                IF TG_OP = 'INSERT' THEN
                    NEW.version := 1;
                ELSE
                    NEW.version := OLD.version + 1;
                END IF;
                RETURN NEW;
            END;
            $$ LANGUAGE plpgsql;
            SQL);

        Schema::create('sync_operations', function (Blueprint $table): void {
            $table->uuid('user_id');
            $table->uuid('op_id');
            $table->string('entity', 32);
            $table->uuid('record_id');
            $table->jsonb('result');
            $table->timestampTz('created_at');

            $table->primary(['user_id', 'op_id']);
            $table->index('created_at');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('sync_operations');
        DB::unprepared('DROP FUNCTION IF EXISTS sync_touch() CASCADE; DROP SEQUENCE IF EXISTS sync_seq;');
    }
};
