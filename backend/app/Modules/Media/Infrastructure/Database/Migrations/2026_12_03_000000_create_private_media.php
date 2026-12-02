<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('media_storage_control', function (Blueprint $table): void {
            $table->integer('id')->primary();
        });
        DB::table('media_storage_control')->insert(['id' => 1]);
        Schema::create('media', function (Blueprint $table): void {
            $table->uuid('id')->primary();
            // SET NULL preserves the disk cleanup manifest during account deletion.
            $table->foreignUuid('user_id')->nullable()->constrained()->nullOnDelete();
            $table->string('purpose', 16);
            $table->char('processed_input_sha256', 64);
            $table->char('thumbnail_input_sha256', 64);
            $table->string('state', 16);
            $table->boolean('deleted')->default(false);
            $table->bigInteger('occupied_bytes');
            $table->integer('version')->default(1);
            $table->bigInteger('sync_seq')->default(0);
            $table->timestampsTz();
            $table->index(['user_id', 'sync_seq']);
        });
        Schema::create('media_variants', function (Blueprint $table): void {
            $table->uuid('media_id');
            $table->foreign('media_id')->references('id')->on('media')->cascadeOnDelete();
            $table->string('variant', 16);
            $table->string('mime_type', 16);
            $table->bigInteger('bytes');
            $table->integer('width');
            $table->integer('height');
            $table->char('sha256', 64);
            $table->primary(['media_id', 'variant']);
        });
        DB::statement('CREATE TRIGGER media_sync_touch BEFORE INSERT OR UPDATE ON media FOR EACH ROW EXECUTE FUNCTION sync_touch()');
    }

    public function down(): void
    {
        Schema::dropIfExists('media_variants');
        Schema::dropIfExists('media');
        Schema::dropIfExists('media_storage_control');
    }
};
