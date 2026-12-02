<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('trip_drafts', function (Blueprint $table): void {
            $table->uuid('id')->primary();
            $table->foreignUuid('user_id')->constrained()->cascadeOnDelete();
            $table->jsonb('input');
            $table->boolean('deleted')->default(false);
            $table->integer('version')->default(1);
            $table->bigInteger('sync_seq')->default(0);
            $table->timestampsTz();
            $table->index(['user_id', 'updated_at']);
        });
        Illuminate\Support\Facades\DB::statement('CREATE TRIGGER trip_drafts_sync_touch BEFORE INSERT OR UPDATE ON trip_drafts FOR EACH ROW EXECUTE FUNCTION sync_touch()');
    }

    public function down(): void
    {
        Schema::dropIfExists('trip_drafts');
    }
};
