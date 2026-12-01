<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::table('data_providers')->insertOrIgnore([
            'id' => 'osm-rivers', 'kind' => 'waterbody', 'name' => 'OpenStreetMap mapped river surfaces',
            'licence' => 'ODbL 1.0', 'attribution' => '© OpenStreetMap contributors',
            'commercial_use' => true, 'cost_model' => 'free', 'priority' => 50,
            'terms_url' => 'https://www.openstreetmap.org/copyright',
            'cost_note' => 'Pinned offline imports; mapped river sections, not a complete river network. Share-alike applies.',
            'capabilities' => '["river_surface_polygons"]', 'resolution' => 'OSM mapped riverbanks; source-dependent coverage',
            'created_at' => now(), 'updated_at' => now(),
        ]);
    }

    public function down(): void
    {
        DB::table('data_providers')->where('id', 'osm-rivers')->delete();
    }
};
