<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        $now = now();
        // Second weather source for averaging (roadmap 2.2.2); terms checked 01.12.2026.
        DB::table('data_providers')->insertOrIgnore([
            'id' => 'fmi-open-data-forecast', 'kind' => 'weather', 'name' => 'FMI open data, edited point forecast (Scandinavia)',
            'licence' => 'CC BY 4.0', 'attribution' => 'Weather data from the Finnish Meteorological Institute', 'commercial_use' => true,
            'terms_url' => 'https://en.ilmatieteenlaitos.fi/open-data-licence', 'cost_model' => 'free',
            'cost_note' => 'No key. Fair use: 20 000 requests a day and 600 in 5 minutes per client.',
            'daily_quota' => 18000, 'rate_limit_per_minute' => 100, 'priority' => 20, 'timeout_seconds' => 10, 'max_attempts' => 2,
            'enabled' => true, 'max_cache_seconds' => 1800, 'capabilities' => '["hourly","72h","forecaster_edited"]',
            'resolution' => 'point, hourly, ~72 h', 'endpoint' => 'https://opendata.fmi.fi/wfs',
            'created_at' => $now, 'updated_at' => $now,
        ]);
        // The area where the stored query answers (checked by probing its edges): Nordic and
        // Baltic countries, Belarus, north-west Russia. Outside it FMI answers 400.
        DB::statement(
            "INSERT INTO provider_coverage (provider_id, country_code, area, quality)
             VALUES ('fmi-open-data-forecast', NULL, ST_Multi(ST_MakeEnvelope(5.0, 54.6, 33.0, 70.9, 4326)), 'model_forecast_edited')",
        );
    }

    public function down(): void
    {
        DB::table('data_providers')->where('id', 'fmi-open-data-forecast')->delete();
    }
};
