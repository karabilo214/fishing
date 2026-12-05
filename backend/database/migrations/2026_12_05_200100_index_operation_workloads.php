<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement("CREATE INDEX operations_active_workloads ON operations (type, status, created_at) WHERE status IN ('pending', 'running')");
        DB::statement("CREATE INDEX operations_recent_failures ON operations (type, updated_at) WHERE status = 'failed'");
    }

    public function down(): void
    {
        DB::statement('DROP INDEX operations_recent_failures');
        DB::statement('DROP INDEX operations_active_workloads');
    }
};
