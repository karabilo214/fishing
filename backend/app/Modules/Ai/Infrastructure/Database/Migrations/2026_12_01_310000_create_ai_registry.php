<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement(<<<'SQL'
            CREATE TABLE ai_models (
                key varchar(128) PRIMARY KEY CHECK (key ~ '^[a-zA-Z0-9][a-zA-Z0-9._:/-]*$'),
                provider varchar(128) NOT NULL CHECK (provider ~ '^[a-zA-Z0-9][a-zA-Z0-9._:/-]*$'),
                remote_model varchar(128) NOT NULL CHECK (remote_model ~ '^[a-zA-Z0-9][a-zA-Z0-9._:/-]*$'),
                accepts_images boolean NOT NULL,
                max_output_tokens integer NOT NULL CHECK (max_output_tokens > 0),
                created_at timestamptz NOT NULL,
                UNIQUE (key, max_output_tokens)
            )
            SQL);
        DB::statement(<<<'SQL'
            CREATE TABLE ai_instruction_versions (
                task_type varchar(64) NOT NULL CHECK (task_type IN (
                    'DAILY_RECOMMENDATION', 'TRIP_RECOMMENDATION', 'WATERBODY_ANALYSIS', 'PHOTO_ANALYSIS',
                    'FISH_RECOGNITION', 'TACKLE_RECOGNITION', 'ZONE_EVALUATION', 'SESSION_RECOMMENDATION',
                    'NO_BITE_ANALYSIS', 'SESSION_SUMMARY'
                )),
                version varchar(128) NOT NULL CHECK (version ~ '^[a-zA-Z0-9][a-zA-Z0-9._:/-]*$'),
                body text NOT NULL CHECK (octet_length(body) BETWEEN 1 AND 100000 AND btrim(body) <> ''),
                sha256 char(64) NOT NULL CHECK (sha256 = encode(sha256(convert_to(body, 'UTF8')), 'hex')),
                created_at timestamptz NOT NULL,
                PRIMARY KEY (task_type, version)
            )
            SQL);
        DB::statement(<<<'SQL'
            CREATE TABLE ai_task_versions (
                task_type varchar(64) NOT NULL,
                version varchar(128) NOT NULL CHECK (version ~ '^[a-zA-Z0-9][a-zA-Z0-9._:/-]*$'),
                model_key varchar(128) NOT NULL,
                model_max_output_tokens integer NOT NULL,
                instruction_version varchar(128) NOT NULL,
                input_contract_version varchar(128) NOT NULL CHECK (input_contract_version ~ '^[a-zA-Z0-9][a-zA-Z0-9._:/-]*$'),
                output_contract_version varchar(128) NOT NULL CHECK (output_contract_version ~ '^[a-zA-Z0-9][a-zA-Z0-9._:/-]*$'),
                max_output_tokens integer NOT NULL CHECK (max_output_tokens > 0 AND max_output_tokens <= model_max_output_tokens),
                created_at timestamptz NOT NULL,
                PRIMARY KEY (task_type, version),
                FOREIGN KEY (model_key, model_max_output_tokens) REFERENCES ai_models(key, max_output_tokens),
                FOREIGN KEY (task_type, instruction_version) REFERENCES ai_instruction_versions(task_type, version)
            )
            SQL);
        DB::unprepared(<<<'SQL'
            CREATE OR REPLACE FUNCTION ai_registry_prevent_change() RETURNS trigger AS $$
            BEGIN
                RAISE EXCEPTION 'AI registry revisions are append-only';
            END;
            $$ LANGUAGE plpgsql;

            CREATE TRIGGER ai_models_append_only BEFORE UPDATE OR DELETE ON ai_models
                FOR EACH ROW EXECUTE FUNCTION ai_registry_prevent_change();
            CREATE TRIGGER ai_instructions_append_only BEFORE UPDATE OR DELETE ON ai_instruction_versions
                FOR EACH ROW EXECUTE FUNCTION ai_registry_prevent_change();
            CREATE TRIGGER ai_tasks_append_only BEFORE UPDATE OR DELETE ON ai_task_versions
                FOR EACH ROW EXECUTE FUNCTION ai_registry_prevent_change();
            SQL);
    }

    public function down(): void
    {
        DB::statement('DROP TABLE ai_task_versions');
        DB::statement('DROP TABLE ai_instruction_versions');
        DB::statement('DROP TABLE ai_models');
        DB::statement('DROP FUNCTION ai_registry_prevent_change()');
    }
};
