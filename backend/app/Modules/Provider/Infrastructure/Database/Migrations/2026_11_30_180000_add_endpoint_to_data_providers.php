<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::statement('ALTER TABLE data_providers ADD COLUMN endpoint varchar(255) NULL');
        // Provider-specific limits the clients must respect (e.g. offline download caps).
        DB::statement("ALTER TABLE data_providers ADD COLUMN settings jsonb NOT NULL DEFAULT '{}'");

        $now = now();
        // ADR-0016: development and first launch on OpenFreeMap (terms checked 30.11.2026).
        DB::table('data_providers')->insertOrIgnore([
            'id' => 'openfreemap-liberty', 'kind' => 'map', 'name' => 'OpenFreeMap (Liberty style)',
            'licence' => 'ODbL data, OpenMapTiles schema', 'attribution' => '© OpenFreeMap © OpenMapTiles © OpenStreetMap contributors',
            'commercial_use' => true, 'terms_url' => 'https://openfreemap.org/tos/', 'cost_model' => 'free',
            'cost_note' => 'No keys or quotas, no warranty; may stop at any time. Offline: up to 3000 tiles and 50 MB per user download, 4 parallel requests, unique User-Agent.',
            'priority' => 50, 'enabled' => true, 'max_cache_seconds' => null,
            'capabilities' => '["vector_tiles","maplibre_style","offline_download"]', 'resolution' => 'zoom 0–14 vector',
            'endpoint' => 'https://tiles.openfreemap.org/styles/liberty',
            'settings' => '{"offline_max_tiles": 3000, "offline_max_bytes": 52428800, "offline_max_parallel": 4}',
            'created_at' => $now, 'updated_at' => $now,
        ]);
        DB::table('provider_coverage')->insert(['provider_id' => 'openfreemap-liberty', 'quality' => 'openstreetmap']);
    }

    public function down(): void
    {
        DB::table('data_providers')->where('id', 'openfreemap-liberty')->delete();
        DB::statement('ALTER TABLE data_providers DROP COLUMN settings');
        DB::statement('ALTER TABLE data_providers DROP COLUMN endpoint');
    }
};
