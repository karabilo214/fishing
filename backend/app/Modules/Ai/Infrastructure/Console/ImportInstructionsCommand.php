<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Console;

use App\Modules\Ai\Application\Instructions\BundledInstructions;
use App\Modules\Ai\Application\Instructions\RankingInstructions;
use App\Modules\Ai\Application\TaskRegistry;
use App\Modules\Ai\Domain\RegistryManifest;
use Illuminate\Console\Command;
use Throwable;

final class ImportInstructionsCommand extends Command
{
    protected $signature = 'ai:instructions:import {--ranking : Import the waterbody ranking candidate only}';
    protected $description = 'Append bundled candidate instructions to the registry without models, task versions or activation';

    public function handle(BundledInstructions $bundle, RankingInstructions $ranking, TaskRegistry $registry): int
    {
        try {
            $registry->import(RegistryManifest::fromJson(($this->option('ranking') ? $ranking->registryJson() : $bundle->registryJson())));
            $this->components->info('Candidate instructions registered. No models, routes, provider calls or release approval created.');
            return self::SUCCESS;
        } catch (Throwable) {
            $this->components->error('Candidate instruction import rejected. Check integrity and immutable version conflicts.');
            return self::FAILURE;
        }
    }
}
