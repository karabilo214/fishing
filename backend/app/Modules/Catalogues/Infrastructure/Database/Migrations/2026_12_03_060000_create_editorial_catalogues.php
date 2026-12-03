<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('catalogue_drafts', function (Blueprint $t): void {
            $t->uuid('id')->primary();
            $t->string('kind', 32);
            $t->uuid('scope_id')->nullable();
            $t->unsignedInteger('version')->default(1);
            $t->string('status', 16)->default('draft');
            $t->char('source_version', 64)->nullable();
            $t->char('base_active_version', 64)->nullable();
            $t->jsonb('payload');
            $t->char('published_version', 64)->nullable();
            $t->timestampTz('created_at');
            $t->timestampTz('updated_at');
        });
        Schema::create('catalogue_publications', function (Blueprint $t): void {
            $t->char('version', 64)->primary();
            $t->string('kind', 32);
            $t->uuid('scope_id')->nullable();
            $t->char('source_version', 64)->nullable();
            $t->jsonb('payload');
            $t->boolean('sealed')->default(false);
            $t->timestampTz('published_at');
        });
        Schema::create('catalogue_heads', function (Blueprint $t): void {
            $t->string('key', 100)->primary();
            $t->char('version', 64)->nullable();
            $t->foreign('version')->references('version')->on('catalogue_publications');
        });
        DB::table('catalogue_heads')->insert([['key' => 'species'],['key' => 'tackle_categories']]);
        Schema::create('curated_species_entries', function (Blueprint $t): void {
            $t->char('version', 64);
            $t->foreign('version')->references('version')->on('catalogue_publications');
            $t->uuid('id');
            $t->foreign('id')->references('id')->on('fish_species');
            $t->text('canonical_json');
            $t->primary(['version','id']);
        });
        Schema::create('curated_species_overlays', function (Blueprint $t): void {
            $t->char('version', 64);
            $t->foreign('version')->references('version')->on('catalogue_publications');
            $t->uuid('id');
            $t->jsonb('payload');
            $t->primary(['version','id']);
        });
        DB::unprepared(<<<'SQL'
            CREATE OR REPLACE FUNCTION protect_catalogue_publication() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'Published catalogue revisions are immutable'; END $$;
            CREATE OR REPLACE FUNCTION seal_catalogue_publication() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
                IF TG_OP='UPDATE' AND OLD.sealed=false AND NEW.sealed=true AND (to_jsonb(OLD)-'sealed')=(to_jsonb(NEW)-'sealed') THEN RETURN NEW; END IF;
                RAISE EXCEPTION 'Published catalogue revisions are immutable'; END $$;
            CREATE TRIGGER catalogue_publications_immutable BEFORE UPDATE OR DELETE ON catalogue_publications FOR EACH ROW EXECUTE FUNCTION seal_catalogue_publication();
            CREATE OR REPLACE FUNCTION admit_catalogue_entry() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
                PERFORM 1 FROM catalogue_publications WHERE version=NEW.version AND sealed=false FOR UPDATE;
                IF NOT FOUND THEN RAISE EXCEPTION 'Catalogue revision is sealed'; END IF; RETURN NEW; END $$;
            CREATE TRIGGER curated_species_entries_admission BEFORE INSERT ON curated_species_entries FOR EACH ROW EXECUTE FUNCTION admit_catalogue_entry();
            CREATE TRIGGER curated_species_overlays_admission BEFORE INSERT ON curated_species_overlays FOR EACH ROW EXECUTE FUNCTION admit_catalogue_entry();
            CREATE TRIGGER curated_species_entries_immutable BEFORE UPDATE OR DELETE ON curated_species_entries FOR EACH ROW EXECUTE FUNCTION protect_catalogue_publication();
            CREATE TRIGGER curated_species_overlays_immutable BEFORE UPDATE OR DELETE ON curated_species_overlays FOR EACH ROW EXECUTE FUNCTION protect_catalogue_publication();
            SQL);
    }
    public function down(): void
    {
        Schema::dropIfExists('curated_species_overlays');
        Schema::dropIfExists('curated_species_entries');
        Schema::dropIfExists('catalogue_heads');
        Schema::dropIfExists('catalogue_publications');
        Schema::dropIfExists('catalogue_drafts');
        DB::statement('DROP FUNCTION IF EXISTS protect_catalogue_publication()');
        DB::statement('DROP FUNCTION IF EXISTS seal_catalogue_publication()');
        DB::statement('DROP FUNCTION IF EXISTS admit_catalogue_entry()');
    }
};
