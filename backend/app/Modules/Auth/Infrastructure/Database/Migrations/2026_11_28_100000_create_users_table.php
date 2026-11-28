<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('users', function (Blueprint $table): void {
            $table->uuid('id')->primary();
            // Stored lower-cased; uniqueness is therefore case-insensitive.
            $table->string('email')->unique();
            $table->timestampTz('email_verified_at')->nullable();
            // Null for accounts that only sign in with Google.
            $table->string('password')->nullable();
            $table->string('locale', 5)->default('en');
            $table->timestampTz('blocked_at')->nullable();
            $table->timestampsTz();
        });

        Schema::create('user_identities', function (Blueprint $table): void {
            $table->uuid('id')->primary();
            $table->foreignUuid('user_id')->constrained()->cascadeOnDelete();
            $table->string('provider', 32);
            $table->string('provider_user_id');
            $table->string('email')->nullable();
            $table->timestampsTz();

            $table->unique(['provider', 'provider_user_id']);
            $table->unique(['user_id', 'provider']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('user_identities');
        Schema::dropIfExists('users');
    }
};
