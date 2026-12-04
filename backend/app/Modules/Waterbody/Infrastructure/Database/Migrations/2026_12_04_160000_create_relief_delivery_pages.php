<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('waterbody_relief_pages', function (Blueprint $table): void {
            $table->uuid('waterbody_id');
            $table->string('dataset_id', 64);
            $table->string('scope_key', 64);
            // -1 is the manifest; other offsets address complete prepared feature groups.
            $table->integer('feature_offset');
            $table->char('revision', 64);
            $table->text('payload');
            $table->char('payload_sha256', 64);
            $table->primary(['waterbody_id', 'dataset_id', 'scope_key', 'feature_offset'], 'relief_pages_primary');
            $table->foreign(['waterbody_id', 'dataset_id', 'scope_key'], 'relief_pages_snapshot_foreign')
                ->references(['waterbody_id', 'dataset_id', 'scope_key'])->on('waterbody_relief_snapshots')->cascadeOnDelete();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('waterbody_relief_pages');
    }
};
