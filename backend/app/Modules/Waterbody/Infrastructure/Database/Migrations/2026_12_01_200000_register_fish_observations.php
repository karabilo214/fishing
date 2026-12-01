<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::table('data_providers')->insertOrIgnore([
            'id' => 'gbif-occurrences', 'kind' => 'biodiversity', 'name' => 'GBIF fish observations',
            'licence' => 'CC0 / CC BY 4.0 per record', 'attribution' => 'GBIF.org and original occurrence datasets',
            'commercial_use' => true, 'terms_url' => 'https://www.gbif.org/terms', 'cost_model' => 'free',
            'endpoint' => 'https://api.gbif.org/v1/occurrence/search', 'priority' => 30,
            'timeout_seconds' => 8, 'max_attempts' => 2,
            'capabilities' => '["georeferenced_fish_observations","per_record_provenance"]',
            'created_at' => now(), 'updated_at' => now(),
        ]);
        DB::table('provider_coverage')->insert(['provider_id' => 'gbif-occurrences', 'quality' => 'published_occurrences']);
    }

    public function down(): void
    {
        DB::table('data_providers')->where('id', 'gbif-occurrences')->delete();
    }
};
