<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement(<<<'SQL'
            CREATE TABLE data_providers (
                id varchar(64) PRIMARY KEY,
                kind varchar(32) NOT NULL,
                name varchar(255) NOT NULL,
                licence varchar(64) NOT NULL,
                attribution varchar(255) NOT NULL,
                commercial_use boolean NOT NULL,
                terms_url varchar(255) NULL,
                cost_model varchar(16) NOT NULL CHECK (cost_model IN ('free', 'free_tier', 'paid')),
                cost_note varchar(255) NULL,
                daily_quota integer NULL CHECK (daily_quota IS NULL OR daily_quota > 0),
                rate_limit_per_minute integer NULL CHECK (rate_limit_per_minute IS NULL OR rate_limit_per_minute > 0),
                priority integer NOT NULL DEFAULT 100,
                enabled boolean NOT NULL DEFAULT true,
                timeout_seconds double precision NOT NULL DEFAULT 10 CHECK (timeout_seconds > 0 AND timeout_seconds <= 60),
                max_attempts smallint NOT NULL DEFAULT 2 CHECK (max_attempts BETWEEN 1 AND 5),
                max_cache_seconds integer NULL,
                capabilities jsonb NOT NULL DEFAULT '[]',
                resolution varchar(64) NULL,
                data_date date NULL,
                created_at timestamptz NOT NULL,
                updated_at timestamptz NOT NULL
            )
            SQL);
        DB::statement('CREATE INDEX data_providers_kind ON data_providers (kind, enabled, priority)');
        // No row means no coverage; a row without an area covers the whole world.
        DB::statement(<<<'SQL'
            CREATE TABLE provider_coverage (
                id bigserial PRIMARY KEY,
                provider_id varchar(64) NOT NULL REFERENCES data_providers (id) ON DELETE CASCADE,
                country_code char(2) NULL,
                area geometry(MultiPolygon, 4326) NULL,
                resolution varchar(64) NULL,
                data_date date NULL,
                quality varchar(32) NULL,
                priority integer NULL
            )
            SQL);
        DB::statement('CREATE INDEX provider_coverage_provider ON provider_coverage (provider_id)');
        DB::statement('CREATE INDEX provider_coverage_area_gist ON provider_coverage USING gist (area)');
        // Journal without coordinates or user data (privacy by default).
        DB::statement(<<<'SQL'
            CREATE TABLE provider_requests (
                id bigserial PRIMARY KEY,
                provider_id varchar(64) NOT NULL,
                kind varchar(32) NOT NULL,
                operation varchar(64) NOT NULL,
                outcome varchar(16) NOT NULL CHECK (outcome IN ('success', 'failure', 'skipped')),
                reason varchar(32) NULL,
                attempt smallint NOT NULL,
                duration_ms integer NOT NULL,
                error varchar(255) NULL,
                created_at timestamptz NOT NULL
            )
            SQL);
        DB::statement('CREATE INDEX provider_requests_provider_time ON provider_requests (provider_id, created_at)');
        DB::statement('CREATE INDEX provider_requests_time ON provider_requests (created_at)');
        DB::statement(<<<'SQL'
            CREATE TABLE provider_usage (
                provider_id varchar(64) NOT NULL,
                day date NOT NULL,
                requests integer NOT NULL DEFAULT 0,
                failures integer NOT NULL DEFAULT 0,
                skipped integer NOT NULL DEFAULT 0,
                PRIMARY KEY (provider_id, day)
            )
            SQL);

        $now = now();
        $providers = [
            [
                'id' => 'met-norway-locationforecast-2.0', 'kind' => 'weather', 'name' => 'MET Norway Locationforecast 2.0',
                'licence' => 'CC BY 4.0', 'attribution' => 'Weather data from MET Norway', 'commercial_use' => true,
                'terms_url' => 'https://api.met.no/doc/TermsOfService', 'cost_model' => 'free',
                'cost_note' => 'Identifying User-Agent required; at most 20 requests per second for the whole application.',
                'rate_limit_per_minute' => 1200, 'priority' => 10, 'max_cache_seconds' => null,
                'capabilities' => '["forecast_hourly","pressure","wind","precipitation","symbol"]', 'resolution' => 'model grid, served per 0.01°',
            ],
            [
                'id' => 'hydrolakes-v10', 'kind' => 'waterbody', 'name' => 'HydroLAKES v1.0',
                'licence' => 'CC BY 4.0', 'attribution' => 'HydroLAKES v1.0, Messager et al. (2016)', 'commercial_use' => true,
                'terms_url' => 'https://www.hydrosheds.org/products/hydrolakes', 'cost_model' => 'free',
                'cost_note' => 'Imported dataset; no API calls.', 'rate_limit_per_minute' => null, 'priority' => 50, 'max_cache_seconds' => null,
                'capabilities' => '["polygons","area","mean_depth_estimate"]', 'resolution' => 'lakes from 10 ha',
            ],
            [
                'id' => 'syke-depth-areas', 'kind' => 'bathymetry', 'name' => 'SYKE lake depth zones',
                'licence' => 'CC BY 4.0', 'attribution' => 'Lähde: SYKE', 'commercial_use' => true,
                'terms_url' => 'https://www.syke.fi/avointieto', 'cost_model' => 'free',
                'cost_note' => 'Imported dataset; no API calls.', 'rate_limit_per_minute' => null, 'priority' => 10, 'max_cache_seconds' => null,
                'capabilities' => '["measured_depth_zones"]', 'resolution' => '1:10000',
            ],
        ];
        foreach ($providers as $provider) {
            DB::table('data_providers')->insertOrIgnore([...$provider, 'created_at' => $now, 'updated_at' => $now]);
        }
        DB::table('provider_coverage')->insert([
            ['provider_id' => 'met-norway-locationforecast-2.0', 'country_code' => null, 'quality' => 'model_forecast'],
            ['provider_id' => 'hydrolakes-v10', 'country_code' => null, 'quality' => 'mapped_modelled_depth'],
        ]);
        // Extent of the SYKE dataset (Syvyysalue.shp.xml).
        DB::statement(
            "INSERT INTO provider_coverage (provider_id, country_code, area, data_date, quality)
             VALUES ('syke-depth-areas', 'FI', ST_Multi(ST_MakeEnvelope(19.30, 59.81, 32.62, 69.61, 4326)), '2016-09-13', 'echo_sounding')",
        );
    }

    public function down(): void
    {
        DB::statement('DROP TABLE IF EXISTS provider_usage');
        DB::statement('DROP TABLE IF EXISTS provider_requests');
        DB::statement('DROP TABLE IF EXISTS provider_coverage');
        DB::statement('DROP TABLE IF EXISTS data_providers');
    }
};
