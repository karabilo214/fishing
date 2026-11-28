<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/*
 * Profile and preferences take part in synchronisation: version + sync_seq maintained by sync_touch().
 */
return new class extends Migration {
    private const array TABLES = ['user_profiles', 'user_preferences'];

    public function up(): void
    {
        foreach (self::TABLES as $table) {
            Schema::table($table, function (Blueprint $blueprint): void {
                $blueprint->unsignedInteger('version')->default(1);
                $blueprint->unsignedBigInteger('sync_seq')->default(0);
            });

            DB::unprepared(<<<SQL
                UPDATE {$table} SET sync_seq = nextval('sync_seq');
                CREATE INDEX {$table}_user_id_sync_seq_index ON {$table} (user_id, sync_seq);
                CREATE TRIGGER {$table}_sync_touch BEFORE INSERT OR UPDATE ON {$table}
                    FOR EACH ROW EXECUTE FUNCTION sync_touch();
                SQL);
        }
    }

    public function down(): void
    {
        foreach (self::TABLES as $table) {
            DB::unprepared("DROP TRIGGER IF EXISTS {$table}_sync_touch ON {$table}");

            Schema::table($table, function (Blueprint $blueprint) use ($table): void {
                $blueprint->dropIndex("{$table}_user_id_sync_seq_index");
                $blueprint->dropColumn(['version', 'sync_seq']);
            });
        }
    }
};
