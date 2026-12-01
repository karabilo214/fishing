<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement('ALTER TABLE operations ADD COLUMN quota_request_key char(64) NULL, ADD COLUMN quota_request_hash char(64) NULL');
        DB::statement('ALTER TABLE operations ADD CONSTRAINT quota_operation_request_unique UNIQUE (user_id, type, quota_request_key)');
        DB::statement('ALTER TABLE operations ADD CONSTRAINT quota_operation_request_pair CHECK ((quota_request_key IS NULL) = (quota_request_hash IS NULL))');
    }

    public function down(): void
    {
        DB::statement('ALTER TABLE operations DROP CONSTRAINT quota_operation_request_pair, DROP CONSTRAINT quota_operation_request_unique');
        DB::statement('ALTER TABLE operations DROP COLUMN quota_request_key, DROP COLUMN quota_request_hash');
    }
};
