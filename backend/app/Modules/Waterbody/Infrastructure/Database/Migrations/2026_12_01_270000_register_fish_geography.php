<?php

declare(strict_types=1);

use App\Modules\Waterbody\Infrastructure\Biology\FishGeographyLists;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::table('data_providers')->insertOrIgnore([
            'id' => FishGeographyLists::SOURCE, 'kind' => 'biodiversity',
            'name' => 'Country fish checklists and reviewed river admission lists',
            'licence' => 'FishBase owner-authorized; referenced geographic facts',
            'attribution' => 'FishBase 26.06; Nakonechna, Chugai, Mudrak (2024)',
            'commercial_use' => true, 'cost_model' => 'free', 'priority' => 10,
            'terms_url' => 'https://fishbaseapi.readme.io/reference/license',
            'capabilities' => '["fish_country_admission","fish_river_admission"]',
            'created_at' => now(), 'updated_at' => now(),
        ]);
    }

    public function down(): void
    {
        DB::table('data_providers')->where('id', FishGeographyLists::SOURCE)->delete();
    }
};
