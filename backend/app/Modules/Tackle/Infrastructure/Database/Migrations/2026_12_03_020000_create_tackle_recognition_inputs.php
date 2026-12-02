<?php

declare(strict_types=1);
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('tackle_recognition_inputs', function (Blueprint $table): void {
            $table->foreignUuid('operation_id')->primary()->constrained('operations')->cascadeOnDelete();
            $table->foreignUuid('user_id')->constrained()->cascadeOnDelete();
            $table->text('input_ciphertext');
            $table->boolean('generated')->default(false);
            $table->timestampTz('created_at');
        });
    }
    public function down(): void
    {
        Schema::dropIfExists('tackle_recognition_inputs');
    }
};
