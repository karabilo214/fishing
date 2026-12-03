<?php

declare(strict_types=1);

namespace App\Modules\Species\Infrastructure\Console;

use App\Modules\Species\Application\EnableCatalogue;
use Illuminate\Console\Command;
use Throwable;

final class EnableSpeciesCommand extends Command
{
    protected $signature = 'species:enable {version : Exact expected active sealed catalogue content SHA-256}';
    protected $description = 'Explicitly enable only the completely published taxonomy catalogue and record console approval';
    public function handle(EnableCatalogue $catalogue): int
    {
        try {
            $changed = $catalogue->enable($this->argument('version'));
            $this->components->info($changed ? 'Species taxonomy catalogue enabled.' : 'Species taxonomy catalogue already enabled; no change.');
            return self::SUCCESS;
        } catch (Throwable) {
            $this->components->error('Species activation rejected: exact active sealed complete version and valid taxonomy registration required.');
            return self::FAILURE;
        }
    }
}
