<?php

declare(strict_types=1);

use App\Modules\Tackle\Domain\Catalogue;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration {
    public function up(): void
    {
        DB::table('tackle_attribute_definitions')->insertOrIgnore(Catalogue::workingDepthField());
    }

    public function down(): void
    {
        DB::table('user_tackle_attributes')->where('key', 'working_depth_m')->delete();
        DB::table('tackle_attribute_definitions')->where('key', 'working_depth_m')->delete();
    }
};
