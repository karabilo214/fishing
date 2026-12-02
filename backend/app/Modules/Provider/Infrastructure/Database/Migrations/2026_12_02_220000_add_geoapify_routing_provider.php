<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        $enabled = DB::table('data_providers')->where('id', 'geoapify-geocoding-v1')->value('enabled') === true;
        DB::table('data_providers')->insertOrIgnore([
            'id' => 'geoapify-routing-v1', 'kind' => 'routing', 'name' => 'Geoapify Routing (Trips)',
            'licence' => 'Geoapify Free Plan Terms; source data licences', 'attribution' => 'Powered by Geoapify; © OpenStreetMap contributors',
            'commercial_use' => true, 'terms_url' => 'https://www.geoapify.com/terms-and-conditions/', 'cost_model' => 'free_tier',
            'cost_note' => 'Approved soft budget: reserve remaining credits; settle 2+floor(distance_m/500000). One request may exceed remaining credits, then stop. Unknown cost consumes reservation. No retry or automatic paid upgrade. Shared 3000-credit ledger.',
            'enabled' => $enabled, 'daily_quota' => 3000, 'rate_limit_per_minute' => 300, 'priority' => 10, 'timeout_seconds' => 10, 'max_attempts' => 1,
            'max_cache_seconds' => null, 'capabilities' => '["driving","distance","duration","planning_geometry"]', 'resolution' => 'source road geometry', 'created_at' => now(), 'updated_at' => now(),
        ]);
        DB::table('provider_coverage')->insert(['provider_id' => 'geoapify-routing-v1', 'country_code' => null, 'quality' => 'road_network']);
    }

    public function down(): void
    {
        DB::table('data_providers')->where('id', 'geoapify-routing-v1')->delete();
    }
};
