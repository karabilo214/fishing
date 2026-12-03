<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('fish_species', function (Blueprint $t): void {
            $t->uuid('id')->primary();
            $t->string('col_id')->unique();
        });
        Schema::create('species_catalogue_releases', function (Blueprint $t): void {
            $t->char('version', 64)->primary();
            $t->boolean('sealed')->default(false);
            $t->unsignedInteger('count');
            $t->unsignedBigInteger('canonical_bytes');
            $t->unsignedBigInteger('canonical_gzip_bytes');
            $t->jsonb('sources');
            $t->jsonb('source_report');
            $t->char('source_sha256', 64);
            $t->char('report_sha256', 64);
            $t->timestampTz('published_at');
        });
        Schema::create('species_catalogue_entries', function (Blueprint $t): void {
            $t->char('version', 64);
            $t->foreign('version')->references('version')->on('species_catalogue_releases');
            $t->uuid('id');
            $t->foreign('id')->references('id')->on('fish_species');
            $t->text('scientific_name');
            $t->text('canonical_json');
            $t->primary(['version','id']);
            $t->unique(['version','scientific_name']);
        });
        Schema::create('species_catalogue_control', function (Blueprint $t): void {
            $t->unsignedSmallInteger('id')->primary();
            $t->char('active_version', 64)->nullable();
            $t->foreign('active_version')->references('version')->on('species_catalogue_releases');
        });
        DB::table('species_catalogue_control')->insert(['id' => 1]);
        DB::table('data_providers')->insertOrIgnore([
            'id' => 'species-taxonomy-catalogue-v1','kind' => 'biodiversity','name' => 'CoL and FishBase prepared taxonomy catalogue',
            'licence' => 'CoL CC BY 4.0; FishBase owner-authorized',
            'attribution' => 'Catalogue of Life; FishBase. Original per-source rights and separate owner permission retained in catalogue metadata.',
            'commercial_use' => true,'cost_model' => 'free','enabled' => false,'priority' => 100,
            'terms_url' => 'https://fishbaseapi.readme.io/reference/license','capabilities' => '["taxonomy","name_aliases"]','created_at' => now(),'updated_at' => now(),
        ]);
        DB::unprepared(<<<'SQL'
            CREATE OR REPLACE FUNCTION species_catalogue_immutable() RETURNS trigger LANGUAGE plpgsql AS $$
            BEGIN RAISE EXCEPTION 'Published species catalogue data is immutable'; END $$;
            CREATE OR REPLACE FUNCTION species_release_seal() RETURNS trigger LANGUAGE plpgsql AS $$
            BEGIN
                IF TG_OP='UPDATE' AND OLD.sealed=false AND NEW.sealed=true AND
                    ROW(NEW.version,NEW.count,NEW.canonical_bytes,NEW.canonical_gzip_bytes,NEW.sources,NEW.source_report,NEW.source_sha256,NEW.report_sha256,NEW.published_at)
                    IS NOT DISTINCT FROM ROW(OLD.version,OLD.count,OLD.canonical_bytes,OLD.canonical_gzip_bytes,OLD.sources,OLD.source_report,OLD.source_sha256,OLD.report_sha256,OLD.published_at)
                THEN RETURN NEW; END IF;
                RAISE EXCEPTION 'Published species releases are immutable';
            END $$;
            CREATE TRIGGER species_release_immutable BEFORE UPDATE OR DELETE ON species_catalogue_releases
                FOR EACH ROW EXECUTE FUNCTION species_release_seal();
            CREATE OR REPLACE FUNCTION species_entry_admit() RETURNS trigger LANGUAGE plpgsql AS $$
            BEGIN
                IF EXISTS(SELECT 1 FROM species_catalogue_releases WHERE version=NEW.version AND sealed=false) THEN RETURN NEW; END IF;
                RAISE EXCEPTION 'Cannot append entries to a sealed species release';
            END $$;
            CREATE TRIGGER species_entry_admit BEFORE INSERT ON species_catalogue_entries
                FOR EACH ROW EXECUTE FUNCTION species_entry_admit();
            CREATE TRIGGER species_identity_immutable BEFORE UPDATE OR DELETE ON fish_species
                FOR EACH ROW EXECUTE FUNCTION species_catalogue_immutable();
            CREATE TRIGGER species_entry_immutable BEFORE UPDATE OR DELETE ON species_catalogue_entries
                FOR EACH ROW EXECUTE FUNCTION species_catalogue_immutable();
            ALTER TABLE species_catalogue_releases ADD CONSTRAINT species_release_valid CHECK (version ~ '^[a-f0-9]{64}$' AND count > 0);
            SQL);
    }
    public function down(): void
    {
        DB::table('data_providers')->where('id', 'species-taxonomy-catalogue-v1')->delete();
        Schema::dropIfExists('species_catalogue_control');
        Schema::dropIfExists('species_catalogue_entries');
        Schema::dropIfExists('species_catalogue_releases');
        Schema::dropIfExists('fish_species');
        DB::statement('DROP FUNCTION IF EXISTS species_catalogue_immutable(),species_release_seal(),species_entry_admit()');
    }
};
