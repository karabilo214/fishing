<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        $now = now();
        DB::table('data_providers')->insertOrIgnore([
            'id' => 'nasa-power-thermal-forcing', 'kind' => 'weather', 'name' => 'NASA POWER thermal forcing',
            'licence' => 'NASA open data', 'attribution' => 'NASA Langley Research Center POWER Project', 'commercial_use' => true,
            'terms_url' => 'https://power.larc.nasa.gov/docs/acknowledgements/', 'cost_model' => 'free',
            'cost_note' => 'Global coarse atmospheric inputs, not local water measurements. Cache and bounded requests.',
            'daily_quota' => 1000, 'rate_limit_per_minute' => 20, 'priority' => 100, 'timeout_seconds' => 20, 'max_attempts' => 1,
            'enabled' => true, 'max_cache_seconds' => 86400,
            'capabilities' => '["historical_daily_thermal_forcing"]',
            'resolution' => 'coarse meteorology/radiation grids; daily UTC',
            'endpoint' => 'https://power.larc.nasa.gov/api/temporal/daily/point',
            'created_at' => $now, 'updated_at' => $now,
        ]);
        DB::table('provider_coverage')->insert([
            'provider_id' => 'nasa-power-thermal-forcing', 'country_code' => null, 'quality' => 'atmospheric_forcing',
        ]);
    }

    public function down(): void
    {
        DB::table('data_providers')->where('id', 'nasa-power-thermal-forcing')->delete();
    }
};
