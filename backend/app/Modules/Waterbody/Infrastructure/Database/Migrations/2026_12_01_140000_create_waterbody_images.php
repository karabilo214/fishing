<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        // Pictures of waterbodies from open sources (decision 01.12.2026): a photo from
        // Wikimedia Commons where one exists, a Copernicus Sentinel-2 view otherwise.
        // Every row keeps what its licence requires to be shown.
        DB::statement(
            "CREATE TABLE waterbody_images (
                waterbody_id uuid NOT NULL REFERENCES waterbodies(id) ON DELETE CASCADE,
                kind varchar(16) NOT NULL CHECK (kind IN ('photo', 'satellite')),
                path varchar(255) NOT NULL,
                sha256 char(64) NOT NULL,
                width smallint NOT NULL,
                height smallint NOT NULL,
                source varchar(64) NOT NULL,
                source_ref varchar(500) NULL,
                author varchar(500) NULL,
                licence varchar(100) NOT NULL,
                licence_url varchar(500) NULL,
                attribution varchar(500) NOT NULL,
                captured_on date NULL,
                created_at timestamptz NOT NULL DEFAULT now(),
                PRIMARY KEY (waterbody_id, kind)
            )",
        );
    }

    public function down(): void
    {
        DB::statement('DROP TABLE IF EXISTS waterbody_images');
    }
};
