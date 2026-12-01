<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        // Official warnings in effect, as issued (spec §4, roadmap 2.2.3). Each refresh replaces
        // the provider's set with its current feed, so updated and cancelled warnings disappear.
        DB::statement(
            'CREATE TABLE weather_alerts (
                provider_id varchar(64) NOT NULL,
                source_id varchar(255) NOT NULL,
                event varchar(64) NOT NULL,
                event_name varchar(255) NULL,
                severity varchar(16) NOT NULL,
                certainty varchar(16) NULL,
                urgency varchar(16) NULL,
                level varchar(8) NULL,
                onset timestamptz NULL,
                expires timestamptz NULL,
                sent timestamptz NULL,
                area_description varchar(500) NULL,
                area geometry(MultiPolygon, 4326) NULL,
                texts jsonb NOT NULL,
                web varchar(500) NULL,
                original text NOT NULL,
                fetched_at timestamptz NOT NULL,
                PRIMARY KEY (provider_id, source_id)
            )',
        );
        DB::statement('CREATE INDEX weather_alerts_area ON weather_alerts USING gist (area)');
    }

    public function down(): void
    {
        DB::statement('DROP TABLE IF EXISTS weather_alerts');
    }
};
