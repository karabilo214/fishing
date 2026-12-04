<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::table('waterbody_relief_snapshots', function (Blueprint $table): void {
            $table->string('scope_key', 64)->default('waterbody');
            $table->dropPrimary();
            $table->primary(['waterbody_id', 'dataset_id', 'scope_key']);
        });
    }

    public function down(): void
    {
        // Survey caches are derived; preserve every original whole-waterbody snapshot.
        DB::table('waterbody_relief_snapshots')->where('scope_key', '<>', 'waterbody')->delete();
        Schema::table('waterbody_relief_snapshots', function (Blueprint $table): void {
            $table->dropPrimary();
            $table->primary(['waterbody_id', 'dataset_id']);
            $table->dropColumn('scope_key');
        });
    }
};
