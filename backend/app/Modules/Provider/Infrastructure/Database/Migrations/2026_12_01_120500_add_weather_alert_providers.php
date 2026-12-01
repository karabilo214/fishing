<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        // Official weather warnings (roadmap 2.2.3); terms checked 01.12.2026.
        $now = now();
        DB::table('data_providers')->insertOrIgnore([
            [
                'id' => 'fmi-cap-warnings', 'kind' => 'weather_alerts', 'name' => 'FMI warnings (CAP 1.2)',
                'licence' => 'CC BY 4.0', 'attribution' => 'Warnings: Finnish Meteorological Institute', 'commercial_use' => true,
                'terms_url' => 'https://en.ilmatieteenlaitos.fi/open-data-licence', 'cost_model' => 'free',
                'cost_note' => 'No key. One feed for the whole country, refreshed every 10 minutes with If-Modified-Since.',
                'daily_quota' => null, 'rate_limit_per_minute' => 10, 'priority' => 10, 'timeout_seconds' => 20, 'max_attempts' => 2,
                'enabled' => true, 'max_cache_seconds' => 600, 'capabilities' => '["cap","polygons","fi","sv","en"]',
                'resolution' => 'warning areas', 'endpoint' => 'https://alerts.fmi.fi/cap/feed/atom_en-GB.xml',
                'created_at' => $now, 'updated_at' => $now,
            ],
            [
                'id' => 'met-norway-metalerts-2.0', 'kind' => 'weather_alerts', 'name' => 'MET Norway MetAlerts 2.0',
                'licence' => 'CC BY 4.0', 'attribution' => 'Warnings: MET Norway', 'commercial_use' => true,
                'terms_url' => 'https://api.met.no/doc/TermsOfService', 'cost_model' => 'free',
                'cost_note' => 'Same terms as Locationforecast: identifying User-Agent, If-Modified-Since.',
                'daily_quota' => null, 'rate_limit_per_minute' => 10, 'priority' => 10, 'timeout_seconds' => 20, 'max_attempts' => 2,
                'enabled' => true, 'max_cache_seconds' => 600, 'capabilities' => '["cap","polygons","nb","en","marine"]',
                'resolution' => 'warning areas', 'endpoint' => 'https://api.met.no/weatherapi/metalerts/2.0/current.json',
                'created_at' => $now, 'updated_at' => $now,
            ],
        ]);
        // Rough outlines (about 20 km) of the areas each service warns for, so "no warnings"
        // is only said where a service is responsible: Finland with its sea areas; mainland
        // Norway with its coastal waters, and Svalbard.
        DB::statement(
            "INSERT INTO provider_coverage (provider_id, country_code, area, quality) VALUES
             ('fmi-cap-warnings', 'FI', ST_GeomFromText('MULTIPOLYGON(((19.0 60.0,21.0 59.5,23.0 59.7,25.0 59.75,27.0 59.85,28.2 60.45,29.8 61.25,31.6 62.9,30.0 63.8,30.6 64.7,29.6 66.2,30.1 67.7,28.7 68.2,28.9 69.1,28.4 69.9,27.0 70.1,25.8 69.6,24.9 68.6,23.0 68.7,21.0 69.3,20.5 69.1,22.4 68.4,23.7 67.0,24.2 65.8,23.6 65.2,21.0 63.5,19.6 62.0,19.0 60.0)))', 4326), 'official_warnings'),
             ('met-norway-metalerts-2.0', 'NO', ST_GeomFromText('MULTIPOLYGON(((4.0 57.5,7.0 57.5,8.5 57.9,10.6 58.7,11.3 58.9,11.8 59.8,12.5 60.5,12.3 61.5,12.1 62.5,12.2 63.5,13.9 64.4,14.3 65.4,15.6 66.5,16.5 67.5,18.2 68.5,20.5 69.1,21.3 69.3,22.4 68.9,23.0 68.75,24.9 68.6,25.8 69.6,27.0 69.95,28.9 69.05,29.2 69.6,31.5 69.8,32.0 71.5,25.0 71.5,18.0 70.6,13.0 68.8,10.0 67.5,6.0 64.0,3.5 61.5,3.0 59.5,4.0 57.5)),((5.0 76.0,35.0 76.0,35.0 81.0,5.0 81.0,5.0 76.0)))', 4326), 'official_warnings')",
        );
    }

    public function down(): void
    {
        DB::table('data_providers')->whereIn('id', ['fmi-cap-warnings', 'met-norway-metalerts-2.0'])->delete();
    }
};
