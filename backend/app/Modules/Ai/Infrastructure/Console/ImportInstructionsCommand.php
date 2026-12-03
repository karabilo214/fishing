<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Console;

use App\Modules\Ai\Application\Instructions\BundledInstructions;
use App\Modules\Ai\Application\Instructions\FishInstructions;
use App\Modules\Ai\Application\Instructions\PlacePhotoInstructions;
use App\Modules\Ai\Application\Instructions\RankingInstructions;
use App\Modules\Ai\Application\TaskRegistry;
use App\Modules\Ai\Domain\RegistryManifest;
use Illuminate\Console\Command;
use InvalidArgumentException;
use Throwable;

final class ImportInstructionsCommand extends Command
{
    protected $signature = 'ai:instructions:import {--place-photo : Use the typed place photo analysis candidate only} {--fish : Use the typed fish recognition candidate only} {--ranking : Import the waterbody ranking candidate only}';
    protected $description = 'Append bundled candidate instructions to the registry without models, task versions or activation';

    public function handle(BundledInstructions $bundle, RankingInstructions $ranking, FishInstructions $fish, PlacePhotoInstructions $placePhoto, TaskRegistry $registry): int
    {
        try {
            if (count(array_filter([$this->option('fish'), $this->option('ranking'), $this->option('place-photo')])) > 1) {
                throw new InvalidArgumentException('Choose one candidate profile.');
            }
            $registry->import(RegistryManifest::fromJson(($this->option('place-photo') ? $placePhoto->registryJson() : ($this->option('fish') ? $fish->registryJson() : ($this->option('ranking') ? $ranking->registryJson() : $bundle->registryJson())))));
            $this->components->info('Candidate instructions registered. No models, routes, provider calls or release approval created.');
            return self::SUCCESS;
        } catch (Throwable) {
            $this->components->error('Candidate instruction import rejected. Check integrity and immutable version conflicts.');
            return self::FAILURE;
        }
    }
}
