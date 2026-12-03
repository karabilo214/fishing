<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Console;

use App\Modules\Ai\Application\Instructions\BundledInstructions;
use App\Modules\Ai\Application\Instructions\FishInstructions;
use App\Modules\Ai\Application\Instructions\PlacePhotoInstructions;
use App\Modules\Ai\Application\Instructions\RankingInstructions;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Console\Command;
use InvalidArgumentException;
use Throwable;

final class ShowInstructionsCommand extends Command
{
    protected $signature = 'ai:instructions:show {task : Exact task type} {--place-photo : Use the typed place photo analysis candidate only} {--fish : Use the typed fish recognition candidate only} {--ranking : Use the separate waterbody ranking candidate}';
    protected $description = 'Show the complete bundled candidate instruction without choosing a model or sending data';

    public function handle(BundledInstructions $bundle, RankingInstructions $ranking, FishInstructions $fish, PlacePhotoInstructions $placePhoto): int
    {
        $task = AiTaskType::tryFrom($this->argument('task'));
        if ($task === null) {
            $this->components->error('Known AI task required.');
            return self::FAILURE;
        }
        try {
            if (count(array_filter([$this->option('fish'), $this->option('ranking'), $this->option('place-photo')])) > 1) {
                throw new InvalidArgumentException('Choose one candidate profile.');
            }
            if ($this->option('fish') && $task !== AiTaskType::FishRecognition) {
                throw new InvalidArgumentException('Fish recognition task required.');
            }
            if ($this->option('ranking') && $task !== AiTaskType::WaterbodyAnalysis) {
                $this->components->error('Waterbody analysis task required.');
                return self::FAILURE;
            }
            if ($this->option('place-photo') && $task !== AiTaskType::PhotoAnalysis) {
                throw new InvalidArgumentException('Photo analysis task required.');
            }
            if ($this->option('place-photo')) {
                $this->line($placePhoto->read()->body);
                return self::SUCCESS;
            }
            $this->line($this->option('fish') ? $fish->read()->body : ($this->option('ranking') ? $ranking->read()->body : $bundle->read($task)->body));
            return self::SUCCESS;
        } catch (Throwable) {
            $this->components->error('Bundled instructions failed integrity verification.');
            return self::FAILURE;
        }
    }
}
