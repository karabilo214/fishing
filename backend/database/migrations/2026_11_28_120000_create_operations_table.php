<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/*
 * Asynchronous operations (spec §27). The user reference is a plain FK: no code dependency on Auth.
 */
return new class extends Migration {
    public function up(): void
    {
        Schema::create('operations', function (Blueprint $table): void {
            $table->uuid('id')->primary();
            $table->foreignUuid('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('type', 64);
            $table->string('status', 16);
            $table->jsonb('payload');
            $table->jsonb('result')->nullable();
            $table->jsonb('error')->nullable();
            $table->unsignedSmallInteger('attempts')->default(0);
            $table->timestampTz('started_at')->nullable();
            $table->timestampTz('finished_at')->nullable();
            $table->timestampsTz();

            $table->index(['user_id', 'created_at']);
            $table->index(['status', 'finished_at']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('operations');
    }
};
