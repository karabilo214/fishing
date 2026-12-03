<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        foreach (['fishing_sessions', 'fishing_session_events', 'fishing_place_photos'] as $name) {
            Schema::create($name, function (Blueprint $table) use ($name): void {
                $table->uuid('id')->primary();
                $table->foreignUuid('user_id')->constrained()->cascadeOnDelete();
                if ($name === 'fishing_sessions') {
                    $table->unique(['id', 'user_id']);
                    $table->timestampTz('started_at', 6);
                    $table->timestampTz('ended_at', 6)->nullable();
                } else {
                    $table->uuid('session_id');
                    $table->foreign(['session_id', 'user_id'])->references(['id', 'user_id'])->on('fishing_sessions')->cascadeOnDelete();
                    if ($name === 'fishing_session_events') {
                        $table->string('kind', 24);
                        $table->timestampTz('occurred_at', 6);
                        $table->timestampTz('recorded_at', 6);
                        $table->timestampTz('mutation_recorded_at', 6);
                    }
                    $table->index(['user_id', 'session_id']);
                }
                $table->boolean('deleted')->default(false);
                $table->text('payload_ciphertext');
                $table->integer('version')->default(1);
                $table->bigInteger('sync_seq')->default(0);
                $table->timestampsTz(6);
                $table->index(['user_id', 'sync_seq']);
            });
            DB::statement("CREATE TRIGGER {$name}_sync_touch BEFORE INSERT OR UPDATE ON {$name} FOR EACH ROW EXECUTE FUNCTION sync_touch()");
        }
        DB::statement('CREATE UNIQUE INDEX fishing_sessions_one_active_owner ON fishing_sessions (user_id) WHERE ended_at IS NULL AND deleted = false');
        DB::statement('ALTER TABLE fishing_sessions ADD CONSTRAINT fishing_session_duration CHECK (ended_at IS NULL OR ended_at >= started_at)');
        Schema::create('fishing_media_links', function (Blueprint $table): void {
            $table->foreignUuid('user_id')->constrained()->cascadeOnDelete();
            $table->string('entity', 32);
            $table->uuid('record_id');
            $table->uuid('media_id');
            $table->primary(['entity', 'record_id', 'media_id']);
            $table->index(['user_id', 'media_id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('fishing_media_links');
        Schema::dropIfExists('fishing_place_photos');
        Schema::dropIfExists('fishing_session_events');
        Schema::dropIfExists('fishing_sessions');
    }
};
