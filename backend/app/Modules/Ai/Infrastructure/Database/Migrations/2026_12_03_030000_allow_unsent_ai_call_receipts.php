<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement('ALTER TABLE ai_provider_calls DROP CONSTRAINT ai_provider_calls_state_check');
        DB::statement("ALTER TABLE ai_provider_calls ADD CONSTRAINT ai_provider_calls_state_check CHECK (state IN ('started','received','accepted','rejected','refused','truncated','late','transport_error','indeterminate','not_sent'))");
        DB::unprepared(<<<'SQL'
            CREATE OR REPLACE FUNCTION ai_call_protect_receipt() RETURNS trigger AS $$
            BEGIN
                IF TG_OP = 'DELETE' THEN
                    IF pg_trigger_depth() > 1 THEN RETURN OLD; END IF;
                    RAISE EXCEPTION 'AI calls cannot be deleted directly';
                END IF;
                IF NEW.state IS DISTINCT FROM OLD.state AND NOT (
                    (OLD.state = 'started' AND NEW.state IN ('received','transport_error','indeterminate','not_sent'))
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
            SQL);
    }

    public function down(): void
    {
        // Preserve existing append-only receipts; an empty database can safely restore the old vocabulary.
        if (DB::table('ai_provider_calls')->where('state', 'not_sent')->exists()) {
            return;
        }
        // Rollback cannot erase durable proof that transport was never invoked.
        DB::statement('ALTER TABLE ai_provider_calls DROP CONSTRAINT ai_provider_calls_state_check');
        DB::statement("ALTER TABLE ai_provider_calls ADD CONSTRAINT ai_provider_calls_state_check CHECK (state IN ('started','received','accepted','rejected','refused','truncated','late','transport_error','indeterminate'))");
        DB::unprepared(<<<'SQL'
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
            SQL);
    }
};
