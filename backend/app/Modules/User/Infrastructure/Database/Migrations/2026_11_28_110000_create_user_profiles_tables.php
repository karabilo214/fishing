<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('user_profiles', function (Blueprint $table): void {
            $table->foreignUuid('user_id')->primary()->constrained('users')->cascadeOnDelete();
            $table->char('public_id', 6)->unique();
            $table->string('nickname', 32)->nullable();
            $table->char('country_code', 2)->nullable();
            $table->string('experience', 16)->nullable();
            $table->string('fishing_from', 8)->nullable();
            $table->timestampsTz();
        });

        Schema::create('user_preferences', function (Blueprint $table): void {
            $table->foreignUuid('user_id')->primary()->constrained('users')->cascadeOnDelete();
            $table->string('length_unit', 4);
            $table->string('distance_unit', 4);
            $table->string('weight_unit', 4);
            $table->string('temperature_unit', 4);
            $table->string('speed_unit', 8);
            $table->string('pressure_unit', 8);
            $table->timestampsTz();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('user_preferences');
        Schema::dropIfExists('user_profiles');
    }
};
