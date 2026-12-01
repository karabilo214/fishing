<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::table('data_providers')->insertOrIgnore([
            'id' => 'lake-fish-reports', 'kind' => 'biodiversity', 'name' => 'Reviewed lake fish presence facts',
            'licence' => 'CC BY 4.0 (FishTactix annotations)', 'attribution' => 'Original reports cited per species record',
            'commercial_use' => true, 'cost_model' => 'free', 'priority' => 10,
            'capabilities' => '["named_waterbody_species_evidence"]', 'created_at' => now(), 'updated_at' => now(),
        ]);
    }

    public function down(): void
    {
        DB::table('data_providers')->where('id', 'lake-fish-reports')->delete();
    }
};
