<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement('ALTER TABLE operations ADD CONSTRAINT operations_id_user_unique UNIQUE (id, user_id)');
        DB::statement(<<<'SQL'
            CREATE TABLE quota_balances (
                id uuid PRIMARY KEY,
                user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                resource varchar(64) NOT NULL,
                limit_units integer NOT NULL CHECK (limit_units >= 0),
                reserved_units integer NOT NULL DEFAULT 0 CHECK (reserved_units >= 0),
                consumed_units integer NOT NULL DEFAULT 0 CHECK (consumed_units >= 0),
                starts_at timestamptz NOT NULL,
                ends_at timestamptz NOT NULL,
                created_at timestamptz NOT NULL,
                updated_at timestamptz NOT NULL,
                CHECK (starts_at < ends_at),
                CHECK (reserved_units::bigint + consumed_units <= limit_units),
                UNIQUE (id, user_id, resource)
            )
            SQL);
        DB::statement('CREATE INDEX quota_balances_owner_period ON quota_balances (user_id, resource, starts_at, ends_at)');
        DB::statement(<<<'SQL'
            CREATE TABLE quota_reservations (
                id uuid PRIMARY KEY,
                operation_id uuid NOT NULL UNIQUE,
                user_id uuid NOT NULL,
                balance_id uuid NOT NULL,
                resource varchar(64) NOT NULL,
                units integer NOT NULL CHECK (units > 0),
                state varchar(24) NOT NULL CHECK (state IN ('CREATED','QUOTA_RESERVED','PROCESSING','VALIDATED','COMMITTED','RELEASED')),
                created_at timestamptz NOT NULL,
                updated_at timestamptz NOT NULL,
                FOREIGN KEY (operation_id, user_id) REFERENCES operations(id, user_id) ON DELETE CASCADE,
                FOREIGN KEY (balance_id, user_id, resource) REFERENCES quota_balances(id, user_id, resource) ON DELETE CASCADE
            )
            SQL);
        DB::statement('CREATE INDEX quota_reservations_owner ON quota_reservations (user_id, operation_id)');
        DB::statement(<<<'SQL'
            CREATE TABLE quota_ledger (
                id uuid PRIMARY KEY,
                sequence bigserial UNIQUE,
                balance_id uuid NOT NULL REFERENCES quota_balances(id) ON DELETE CASCADE,
                reservation_id uuid NULL REFERENCES quota_reservations(id) ON DELETE CASCADE,
                command_id uuid NULL UNIQUE,
                event varchar(24) NOT NULL CHECK (event IN ('ALLOCATED','LIMIT_CHANGED','CREATED','QUOTA_RESERVED','PROCESSING','VALIDATED','COMMITTED','RELEASED')),
                limit_delta integer NOT NULL DEFAULT 0,
                reserved_delta integer NOT NULL DEFAULT 0,
                consumed_delta integer NOT NULL DEFAULT 0,
                requested_limit_units integer NULL CHECK (requested_limit_units >= 0),
                created_at timestamptz NOT NULL,
                UNIQUE (reservation_id, event)
            )
            SQL);
        DB::statement('CREATE INDEX quota_ledger_balance_time ON quota_ledger (balance_id, created_at)');
    }

    public function down(): void
    {
        DB::statement('DROP TABLE quota_ledger');
        DB::statement('DROP TABLE quota_reservations');
        DB::statement('DROP TABLE quota_balances');
        DB::statement('ALTER TABLE operations DROP CONSTRAINT operations_id_user_unique');
    }
};
