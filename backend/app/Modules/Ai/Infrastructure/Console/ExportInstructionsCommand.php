<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Console;

use App\Modules\Ai\Application\Instructions\BundledInstructions;
use App\Modules\Ai\Application\Instructions\FishInstructions;
use App\Modules\Ai\Application\Instructions\PlacePhotoInstructions;
use App\Modules\Ai\Application\Instructions\RankingInstructions;
use Illuminate\Console\Command;
use InvalidArgumentException;
use Throwable;

final class ExportInstructionsCommand extends Command
{
    protected $signature = 'ai:instructions:export {--place-photo : Use the typed place photo analysis candidate only} {--fish : Use the typed fish recognition candidate only} {--ranking : Export the waterbody ranking candidate only}';
    protected $description = 'Export the pinned instructions-only registry manifest without model defaults or routes';

    public function handle(BundledInstructions $bundle, RankingInstructions $ranking, FishInstructions $fish, PlacePhotoInstructions $placePhoto): int
    {
        try {
            if (count(array_filter([$this->option('fish'), $this->option('ranking'), $this->option('place-photo')])) > 1) {
                throw new InvalidArgumentException('Choose one candidate profile.');
            }
            $this->line(($this->option('place-photo') ? $placePhoto->registryJson() : ($this->option('fish') ? $fish->registryJson() : ($this->option('ranking') ? $ranking->registryJson() : $bundle->registryJson()))));
            return self::SUCCESS;
        } catch (Throwable) {
            $this->components->error('Bundled instructions failed integrity verification.');
            return self::FAILURE;
        }
    }
}
