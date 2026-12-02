<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::table('data_providers')->insertOrIgnore([
            'id' => 'geoapify-geocoding-v1', 'kind' => 'geocoding', 'name' => 'Geoapify Geocoding and Timezone (Free)',
            'licence' => 'Geoapify Free Plan Terms; source data licences',
            'attribution' => 'Powered by Geoapify; © OpenStreetMap contributors', 'commercial_use' => true,
            'terms_url' => 'https://www.geoapify.com/terms-and-conditions/', 'cost_model' => 'free_tier',
            'cost_note' => 'Free only: 3000 combined search/reverse/timezone attempts per rolling 24 hours; 5 requests/second globally. Attribution and source credits required. No paid spillover.',
            'enabled' => false, 'daily_quota' => 3000, 'rate_limit_per_minute' => 300,
            'priority' => 10, 'timeout_seconds' => 10, 'max_attempts' => 2, 'max_cache_seconds' => null,
            'capabilities' => '["explicit_search","reverse_geocoding","iana_timezone"]', 'resolution' => 'source place or selected coordinates',
            'created_at' => now(), 'updated_at' => now(),
        ]);
        DB::table('provider_coverage')->insert(['provider_id' => 'geoapify-geocoding-v1', 'country_code' => null, 'quality' => 'global_place_lookup']);
    }

    public function down(): void
    {
        DB::table('data_providers')->where('id', 'geoapify-geocoding-v1')->delete();
    }
};
