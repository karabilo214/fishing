<?php

declare(strict_types=1);

use App\Modules\Waterbody\Infrastructure\Biology\FishHabitatProfiles;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::table('data_providers')->insertOrIgnore([
            'id' => FishHabitatProfiles::SOURCE, 'kind' => 'biodiversity',
            'name' => 'FishBase inland habitat admission profiles',
            'licence' => 'FishBase; use confirmed by project owner',
            'attribution' => 'FishBase 26.06, ecology and migration references retained in profiles',
            'commercial_use' => true, 'cost_model' => 'free', 'priority' => 10,
            'terms_url' => 'https://fishbaseapi.readme.io/reference/license',
            'capabilities' => '["freshwater_habitat","lake_habitat","river_habitat","migration"]',
            'created_at' => now(), 'updated_at' => now(),
        ]);
    }

    public function down(): void
    {
        DB::table('data_providers')->where('id', FishHabitatProfiles::SOURCE)->delete();
    }
};
