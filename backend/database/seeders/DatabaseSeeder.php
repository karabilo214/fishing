<?php

declare(strict_types=1);

namespace Database\Seeders;

use App\Modules\Auth\Domain\Models\User;
use Illuminate\Database\Console\Seeds\WithoutModelEvents;
use Illuminate\Database\Seeder;

class DatabaseSeeder extends Seeder
{
    use WithoutModelEvents;

    /**
     * Seed the application's database.
     */
    public function run(): void
    {
        // Local development account: test@example.com / password
        User::factory()->create(['email' => 'test@example.com']);
    }
}
