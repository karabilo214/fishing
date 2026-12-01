<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        $now = now();
        foreach ([
            [
                'id' => 'globathy-v1', 'name' => 'GLOBathy model grids', 'licence' => 'CC0 1.0',
                'attribution' => 'GLOBathy, Khazaei et al. (2022), doi:10.1038/s41597-022-01132-9',
                'terms_url' => 'https://doi.org/10.6084/m9.figshare.13404635.v1', 'priority' => 100,
                'capabilities' => '["modelled_depth_grid","broad_area_only"]',
                'resolution' => 'native 1 arc second; large grids may be area-averaged',
            ],
            [
                'id' => 'nve-depth-observations', 'name' => 'NVE lake survey observations', 'licence' => 'NLOD 1.0',
                'attribution' => 'Norges vassdrags- og energidirektorat (NVE)',
                'terms_url' => 'https://kartkatalog.geonorge.no/api/getdata/823b8639-9a49-41bf-8571-3608435eb149', 'priority' => 20,
                'capabilities' => '["measured_points","measured_contours","survey_metadata"]',
                'resolution' => 'varies by survey; vertical datum requires review',
            ],
        ] as $provider) {
            DB::table('data_providers')->insertOrIgnore([
                ...$provider, 'kind' => 'bathymetry', 'commercial_use' => true, 'cost_model' => 'free',
                'cost_note' => 'Imported local dataset; coverage is determined by linked waterbody records, no live requests.',
                'created_at' => $now, 'updated_at' => $now,
            ]);
        }
        // No live-provider coverage rows: these adapters only read imported per-lake records.
    }

    public function down(): void
    {
        DB::table('data_providers')->whereIn('id', ['globathy-v1', 'nve-depth-observations'])->delete();
    }
};
