<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        DB::table('data_providers')->insertOrIgnore([
            'id' => 'freshwater-basins-202412', 'kind' => 'biodiversity', 'name' => 'Global freshwater fish basin distribution (December 2024)',
            'licence' => 'CC BY 4.0', 'attribution' => 'Ding (2026), Tedesco et al. (2017); doi:10.5281/zenodo.19511163',
            'commercial_use' => true, 'cost_model' => 'free', 'priority' => 30,
            'capabilities' => '["drainage_basin_species_context"]', 'created_at' => now(), 'updated_at' => now(),
        ]);
        Schema::create('fish_distribution_datasets', function (Blueprint $table): void {
            $table->string('id')->primary();
            $table->string('provider_id');
            $table->foreign('provider_id')->references('id')->on('data_providers');
            $table->jsonb('metadata');
            $table->char('file_sha256', 64);
            $table->timestampTz('imported_at');
        });
        Schema::create('fish_distribution_basins', function (Blueprint $table): void {
            $table->string('dataset_id');
            $table->foreign('dataset_id')->references('id')->on('fish_distribution_datasets')->cascadeOnDelete();
            $table->string('source_id');
            $table->string('name');
            $table->string('realm');
            $table->primary(['dataset_id', 'source_id']);
        });
        DB::statement('ALTER TABLE fish_distribution_basins ADD COLUMN geom geometry(MultiPolygon,4326) NOT NULL');
        DB::statement('CREATE INDEX fish_distribution_basins_geom_idx ON fish_distribution_basins USING gist (geom)');
        Schema::create('fish_distribution_species', function (Blueprint $table): void {
            $table->string('dataset_id');
            $table->foreign('dataset_id')->references('id')->on('fish_distribution_datasets')->cascadeOnDelete();
            $table->string('scientific_name');
            $table->uuid('biological_species_id')->nullable();
            $table->string('family');
            $table->text('source_references');
            $table->primary(['dataset_id', 'scientific_name']);
        });
        Schema::create('fish_distribution_links', function (Blueprint $table): void {
            $table->string('dataset_id');
            $table->string('basin_id');
            $table->string('scientific_name');
            $table->foreign(['dataset_id', 'basin_id'])->references(['dataset_id', 'source_id'])->on('fish_distribution_basins')->cascadeOnDelete();
            $table->foreign(['dataset_id', 'scientific_name'])->references(['dataset_id', 'scientific_name'])->on('fish_distribution_species')->cascadeOnDelete();
            $table->primary(['dataset_id', 'basin_id', 'scientific_name']);
            $table->index(['dataset_id', 'scientific_name'], 'fish_distribution_links_species_idx');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('fish_distribution_links');
        Schema::dropIfExists('fish_distribution_species');
        Schema::dropIfExists('fish_distribution_basins');
        Schema::dropIfExists('fish_distribution_datasets');
        DB::table('data_providers')->where('id', 'freshwater-basins-202412')->delete();
    }
};
