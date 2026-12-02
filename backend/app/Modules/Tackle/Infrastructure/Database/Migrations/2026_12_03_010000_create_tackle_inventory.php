<?php

declare(strict_types=1);

use App\Modules\Tackle\Domain\Catalogue;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::create('tackle_categories', function (Blueprint $table): void {
            $table->string('id', 16)->primary();
            $table->jsonb('labels');
            $table->integer('position');
        });
        foreach (Catalogue::categories() as $id => $labels) {
            DB::table('tackle_categories')->insert(['id' => $id, 'labels' => json_encode($labels, JSON_THROW_ON_ERROR), 'position' => array_search($id, array_keys(Catalogue::categories()), true)]);
        }
        Schema::create('tackle_attribute_definitions', function (Blueprint $table): void {
            $table->string('key', 32)->primary();
            $table->string('type', 16);
            $table->boolean('required');
            $table->string('unit', 8)->nullable();
        });
        foreach (Catalogue::fields() as $field) {
            DB::table('tackle_attribute_definitions')->insert([...$field, 'unit' => $field['unit'] ?? null]);
        }
        Schema::create('user_tackle', function (Blueprint $table): void {
            $table->uuid('id')->primary();
            $table->foreignUuid('user_id')->constrained()->cascadeOnDelete();
            $table->string('category', 16);
            $table->foreign('category')->references('id')->on('tackle_categories');
            $table->text('name');
            $table->integer('quantity')->default(1);
            $table->boolean('available')->default(true);
            $table->boolean('archived')->default(false);
            $table->boolean('deleted')->default(false);
            $table->char('create_sha256', 64);
            $table->jsonb('delete_outcome')->nullable();
            $table->integer('version')->default(1);
            $table->bigInteger('sync_seq')->default(0);
            $table->timestampsTz();
            $table->index(['user_id', 'sync_seq']);
        });
        DB::statement('ALTER TABLE user_tackle ADD CONSTRAINT user_tackle_quantity_nonnegative CHECK (quantity >= 0)');
        Schema::create('user_tackle_attributes', function (Blueprint $table): void {
            $table->uuid('tackle_id');
            $table->foreign('tackle_id')->references('id')->on('user_tackle')->cascadeOnDelete();
            $table->string('key', 32);
            $table->foreign('key')->references('key')->on('tackle_attribute_definitions');
            $table->jsonb('value');
            $table->primary(['tackle_id', 'key']);
        });
        Schema::create('tackle_photos', function (Blueprint $table): void {
            $table->uuid('tackle_id');
            $table->foreign('tackle_id')->references('id')->on('user_tackle')->cascadeOnDelete();
            $table->uuid('media_id');
            $table->integer('position');
            $table->primary(['tackle_id', 'media_id']);
        });
        DB::statement('CREATE TRIGGER user_tackle_sync_touch BEFORE INSERT OR UPDATE ON user_tackle FOR EACH ROW EXECUTE FUNCTION sync_touch()');
    }
    public function down(): void
    {
        Schema::dropIfExists('tackle_photos');
        Schema::dropIfExists('user_tackle_attributes');
        Schema::dropIfExists('user_tackle');
        Schema::dropIfExists('tackle_attribute_definitions');
        Schema::dropIfExists('tackle_categories');
    }
};
