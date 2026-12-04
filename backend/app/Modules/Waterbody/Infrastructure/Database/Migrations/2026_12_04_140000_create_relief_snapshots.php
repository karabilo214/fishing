<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('waterbody_relief_snapshots', function (Blueprint $table): void {
            $table->foreignUuid('waterbody_id')->constrained()->cascadeOnDelete();
            $table->string('dataset_id', 64);
            $table->foreign('dataset_id')->references('id')->on('bathymetry_datasets')->cascadeOnDelete();
            $table->primary(['waterbody_id', 'dataset_id']);
            $table->char('input_fingerprint', 64);
            $table->char('revision', 64);
            // Preserve float serialization for content-hash verification; jsonb normalizes JSON.
            $table->text('artifact_json');
            $table->timestampTz('built_at', 6);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('waterbody_relief_snapshots');
    }
};
