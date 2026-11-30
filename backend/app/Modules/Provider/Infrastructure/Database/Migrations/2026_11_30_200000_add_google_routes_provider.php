<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        $now = now();
        DB::table('data_providers')->insertOrIgnore([
            'id' => 'google-routes-v2', 'kind' => 'routing', 'name' => 'Google Routes API (Compute Routes)',
            'licence' => 'Google Maps Platform Terms', 'attribution' => 'Google', 'commercial_use' => true,
            'terms_url' => 'https://cloud.google.com/maps-platform/terms', 'cost_model' => 'free_tier',
            'cost_note' => 'Essentials tier without traffic: a monthly free allowance, then paid per request. Daily quota caps spending.',
            // Guards the bill: about 9 000 requests a month at most.
            'daily_quota' => 300, 'rate_limit_per_minute' => 600, 'priority' => 10, 'timeout_seconds' => 10, 'max_attempts' => 2,
            'max_cache_seconds' => null, 'capabilities' => '["driving","walking","cycling","distance","duration"]',
            'resolution' => 'road network', 'created_at' => $now, 'updated_at' => $now,
        ]);
        DB::table('provider_coverage')->insert(['provider_id' => 'google-routes-v2', 'country_code' => null, 'quality' => 'road_network']);
    }

    public function down(): void
    {
        DB::table('data_providers')->where('id', 'google-routes-v2')->delete();
    }
};
