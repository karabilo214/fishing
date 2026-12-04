<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('recommendation_feedback', function (Blueprint $table): void {
            $table->uuid('id')->primary();
            $table->foreignUuid('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('task_type', 64);
            $table->string('task_version');
            $table->text('advice_ciphertext');
            $table->string('response', 32)->nullable();
            $table->integer('version')->default(1);
            $table->bigInteger('sync_seq')->default(0);
            $table->timestampsTz();
            $table->index(['user_id', 'sync_seq']);
        });
        DB::statement("ALTER TABLE recommendation_feedback ADD CONSTRAINT recommendation_feedback_response CHECK (response IS NULL OR response IN ('helped', 'not_helped', 'not_tried'))");
        DB::statement('CREATE TRIGGER recommendation_feedback_sync_touch BEFORE INSERT OR UPDATE ON recommendation_feedback FOR EACH ROW EXECUTE FUNCTION sync_touch()');
    }

    public function down(): void
    {
        Schema::dropIfExists('recommendation_feedback');
    }
};
