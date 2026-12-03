<?php

declare(strict_types=1);
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('waterbody_localized_names', function (Blueprint $table): void {
            $table->foreignUuid('waterbody_id')->constrained('waterbodies')->cascadeOnDelete();
            $table->string('dataset_id', 64);
            $table->string('language', 2);
            $table->string('name', 255);
            $table->smallInteger('priority');
            $table->string('source_ref', 255);
            $table->string('licence', 64);
            $table->string('attribution', 255);
            $table->primary(['waterbody_id','dataset_id','language']);
            $table->index(['waterbody_id','language','priority']);
        });
    }
    public function down(): void
    {
        Schema::dropIfExists('waterbody_localized_names');
    }
};
