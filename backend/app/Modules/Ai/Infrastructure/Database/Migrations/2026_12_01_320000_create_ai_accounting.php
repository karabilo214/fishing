<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement(<<<'SQL'
            CREATE TABLE ai_requests (
                id uuid PRIMARY KEY,
                operation_id uuid NOT NULL UNIQUE,
                user_id uuid NOT NULL,
                task_type varchar(64) NOT NULL CHECK (task_type IN ('DAILY_RECOMMENDATION','TRIP_RECOMMENDATION','WATERBODY_ANALYSIS','PHOTO_ANALYSIS','FISH_RECOGNITION','TACKLE_RECOGNITION','ZONE_EVALUATION','SESSION_RECOMMENDATION','NO_BITE_ANALYSIS','SESSION_SUMMARY')),
                input_sha256 char(64) NOT NULL CHECK (input_sha256 ~ '^[a-f0-9]{64}$'),
                plan_snapshot jsonb NULL CHECK (plan_snapshot IS NULL OR jsonb_typeof(plan_snapshot) = 'object'),
                state varchar(24) NOT NULL CHECK (state IN ('running','validated','failed','indeterminate')),
                error_code varchar(64) NULL,
                error_status integer NULL CHECK (error_status BETWEEN 400 AND 599),
                created_at timestamptz NOT NULL,
                finished_at timestamptz NULL,
                FOREIGN KEY (operation_id, user_id) REFERENCES operations(id, user_id) ON DELETE CASCADE
            )
            SQL);
        DB::statement('CREATE INDEX ai_requests_owner_time ON ai_requests (user_id, created_at)');
        DB::statement(<<<'SQL'
            CREATE TABLE ai_provider_calls (
                id uuid PRIMARY KEY,
                request_id uuid NOT NULL REFERENCES ai_requests(id) ON DELETE CASCADE,
                position smallint NOT NULL CHECK (position BETWEEN 1 AND 2),
                provider varchar(128) NOT NULL,
                model_key varchar(128) NOT NULL REFERENCES ai_models(key),
                remote_model varchar(128) NOT NULL,
                task_version varchar(128) NOT NULL,
                instruction_version varchar(128) NOT NULL,
                instruction_sha256 char(64) NOT NULL,
                input_contract_version varchar(128) NOT NULL,
                output_contract_version varchar(128) NOT NULL,
                max_output_tokens integer NOT NULL CHECK (max_output_tokens > 0),
                idempotency_key char(64) NOT NULL UNIQUE CHECK (idempotency_key ~ '^[a-f0-9]{64}$'),
                provider_request_id varchar(256) NULL,
                state varchar(24) NOT NULL CHECK (state IN ('started','received','accepted','rejected','refused','truncated','late','transport_error','indeterminate')),
                failure_code varchar(64) NULL,
                usage_reported boolean NOT NULL DEFAULT false,
                cost_amount numeric(48,24) NULL CHECK (cost_amount >= 0),
                cost_currency char(3) NULL CHECK (cost_currency ~ '^[A-Z]{3}$'),
                started_at timestamptz NOT NULL,
                finished_at timestamptz NULL,
                duration_ms bigint NULL CHECK (duration_ms >= 0),
                UNIQUE (request_id, position),
                CHECK ((cost_amount IS NULL) = (cost_currency IS NULL))
            )
            SQL);
        DB::statement('CREATE INDEX ai_provider_calls_provider_time ON ai_provider_calls (provider, started_at)');
        DB::statement(<<<'SQL'
            CREATE TABLE ai_usage (
                id uuid PRIMARY KEY,
                call_id uuid NOT NULL REFERENCES ai_provider_calls(id) ON DELETE CASCADE,
                meter varchar(64) NOT NULL CHECK (meter ~ '^[a-z][a-z0-9_]{0,63}$'),
                quantity bigint NOT NULL CHECK (quantity >= 0),
                unit varchar(32) NOT NULL CHECK (unit ~ '^[a-z][a-z0-9_]{0,31}$'),
                created_at timestamptz NOT NULL,
                UNIQUE (call_id, meter)
            )
            SQL);
        DB::statement(<<<'SQL'
            CREATE TABLE ai_request_results (
                request_id uuid PRIMARY KEY REFERENCES ai_requests(id) ON DELETE CASCADE,
                ciphertext text NOT NULL,
                created_at timestamptz NOT NULL
            )
            SQL);
        DB::unprepared(<<<'SQL'
            CREATE OR REPLACE FUNCTION ai_request_protect_identity() RETURNS trigger AS $$
            BEGIN
                IF TG_OP = 'DELETE' THEN
                    IF pg_trigger_depth() > 1 THEN RETURN OLD; END IF;
                    RAISE EXCEPTION 'AI request metadata cannot be deleted directly';
                END IF;
                IF NEW.state IS DISTINCT FROM OLD.state AND NOT (
                    (OLD.state = 'running' AND NEW.state IN ('validated','failed','indeterminate'))
                    OR (OLD.state = 'validated' AND NEW.state = 'indeterminate')
                ) THEN
                    RAISE EXCEPTION 'Invalid AI request state transition';
                END IF;
                IF ROW(NEW.id, NEW.operation_id, NEW.user_id, NEW.task_type, NEW.input_sha256, NEW.created_at)
                    IS DISTINCT FROM ROW(OLD.id, OLD.operation_id, OLD.user_id, OLD.task_type, OLD.input_sha256, OLD.created_at)
                    OR (OLD.plan_snapshot IS NOT NULL AND NEW.plan_snapshot IS DISTINCT FROM OLD.plan_snapshot) THEN
                    RAISE EXCEPTION 'AI request identity and plan are immutable';
                END IF;
                RETURN NEW;
            END;
            $$ LANGUAGE plpgsql;
            CREATE TRIGGER ai_request_identity BEFORE UPDATE OR DELETE ON ai_requests
                FOR EACH ROW EXECUTE FUNCTION ai_request_protect_identity();

            CREATE OR REPLACE FUNCTION ai_call_protect_receipt() RETURNS trigger AS $$
            BEGIN
                IF TG_OP = 'DELETE' THEN
                    IF pg_trigger_depth() > 1 THEN RETURN OLD; END IF;
                    RAISE EXCEPTION 'AI calls cannot be deleted directly';
                END IF;
                IF NEW.state IS DISTINCT FROM OLD.state AND NOT (
                    (OLD.state = 'started' AND NEW.state IN ('received','transport_error','indeterminate'))
                    OR (OLD.state = 'received' AND NEW.state IN ('accepted','rejected','refused','truncated','late'))
                ) THEN
                    RAISE EXCEPTION 'Invalid AI call state transition';
                END IF;
                IF ROW(NEW.id, NEW.request_id, NEW.position, NEW.provider, NEW.model_key, NEW.remote_model,
                    NEW.task_version, NEW.instruction_version, NEW.instruction_sha256, NEW.input_contract_version,
                    NEW.output_contract_version, NEW.max_output_tokens, NEW.idempotency_key, NEW.started_at)
                    IS DISTINCT FROM ROW(OLD.id, OLD.request_id, OLD.position, OLD.provider, OLD.model_key, OLD.remote_model,
                    OLD.task_version, OLD.instruction_version, OLD.instruction_sha256, OLD.input_contract_version,
                    OLD.output_contract_version, OLD.max_output_tokens, OLD.idempotency_key, OLD.started_at)
                    OR (OLD.state <> 'started' AND ROW(NEW.provider_request_id, NEW.usage_reported, NEW.cost_amount,
                    NEW.cost_currency, NEW.finished_at, NEW.duration_ms) IS DISTINCT FROM ROW(OLD.provider_request_id,
                    OLD.usage_reported, OLD.cost_amount, OLD.cost_currency, OLD.finished_at, OLD.duration_ms)) THEN
                    RAISE EXCEPTION 'AI call identity and recorded usage are immutable';
                END IF;
                RETURN NEW;
            END;
            $$ LANGUAGE plpgsql;
            CREATE TRIGGER ai_call_receipt BEFORE UPDATE OR DELETE ON ai_provider_calls
                FOR EACH ROW EXECUTE FUNCTION ai_call_protect_receipt();

            CREATE OR REPLACE FUNCTION ai_usage_prevent_change() RETURNS trigger AS $$
            BEGIN
                IF TG_OP = 'DELETE' AND pg_trigger_depth() > 1 THEN
                    RETURN OLD;
                END IF;
                RAISE EXCEPTION 'AI usage is immutable';
            END;
            $$ LANGUAGE plpgsql;
            CREATE TRIGGER ai_usage_immutable BEFORE UPDATE OR DELETE ON ai_usage
                FOR EACH ROW EXECUTE FUNCTION ai_usage_prevent_change();
            SQL);
    }

    public function down(): void
    {
        DB::statement('DROP TABLE ai_request_results');
        DB::statement('DROP TABLE ai_usage');
        DB::statement('DROP TABLE ai_provider_calls');
        DB::statement('DROP TABLE ai_requests');
        DB::statement('DROP FUNCTION ai_usage_prevent_change()');
        DB::statement('DROP FUNCTION ai_call_protect_receipt()');
        DB::statement('DROP FUNCTION ai_request_protect_identity()');
    }
};
