<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('fishing_pressure_consents', function (Blueprint $t): void {
            $t->foreignUuid('user_id')->primary()->constrained()->cascadeOnDelete();
            $t->boolean('enabled')->default(false);
            $t->integer('version')->default(1);
            $t->bigInteger('sync_seq')->default(0)->index();
            $t->timestampsTz(6);
        });
        DB::statement('CREATE TRIGGER fishing_pressure_consents_touch BEFORE INSERT OR UPDATE ON fishing_pressure_consents FOR EACH ROW EXECUTE FUNCTION sync_touch()');
        Schema::create('fishing_pressure_observations', function (Blueprint $t): void {
            $t->uuid('session_id')->primary();
            $t->foreignUuid('user_id')->constrained()->cascadeOnDelete();
            $t->foreign(['session_id', 'user_id'])->references(['id', 'user_id'])->on('fishing_sessions')->cascadeOnDelete();
            $t->string('source_revision', 64);
            $t->text('payload_ciphertext')->nullable();
            $t->boolean('deleted')->default(false);
            $t->integer('version')->default(1);
            $t->bigInteger('sync_seq')->default(0)->index();
            $t->timestampsTz(6);
        });
        // Internal invalidations only. Observations are never registered in the client sync registry.
        DB::statement('CREATE TRIGGER fishing_pressure_observations_touch BEFORE INSERT OR UPDATE ON fishing_pressure_observations FOR EACH ROW EXECUTE FUNCTION sync_touch()');
    }

    public function down(): void
    {
        Schema::dropIfExists('fishing_pressure_observations');
        Schema::dropIfExists('fishing_pressure_consents');
    }
};
