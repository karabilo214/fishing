<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        // Synchronised set of a user's favourite waterbodies (roadmap 2.3.6). A removal stays as a
        // tombstone (deleted) so that other devices learn about it; version and sync_seq come from
        // sync_touch().
        DB::statement(<<<'SQL'
            CREATE TABLE favorite_waterbodies (
                user_id uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
                waterbody_id uuid NOT NULL REFERENCES waterbodies (id) ON DELETE CASCADE,
                deleted boolean NOT NULL DEFAULT false,
                version integer NOT NULL DEFAULT 1,
                sync_seq bigint NOT NULL DEFAULT 0,
                created_at timestamptz NOT NULL,
                updated_at timestamptz NOT NULL,
                PRIMARY KEY (user_id, waterbody_id)
            )
            SQL);
        DB::statement('CREATE INDEX favorite_waterbodies_user_sync ON favorite_waterbodies (user_id, sync_seq)');
        DB::statement('CREATE TRIGGER favorite_waterbodies_sync_touch BEFORE INSERT OR UPDATE ON favorite_waterbodies
            FOR EACH ROW EXECUTE FUNCTION sync_touch()');
    }

    public function down(): void
    {
        DB::statement('DROP TABLE IF EXISTS favorite_waterbodies');
    }
};
