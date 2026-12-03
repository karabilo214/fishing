<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Console;

use App\Modules\Ai\Application\Instructions\BundledInstructions;
use App\Modules\Ai\Application\Instructions\FishInstructions;
use App\Modules\Ai\Application\Instructions\RankingInstructions;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Console\Command;
use InvalidArgumentException;
use Throwable;

final class ShowInstructionsCommand extends Command
{
    protected $signature = 'ai:instructions:show {task : Exact task type} {--fish : Use the typed fish recognition candidate only} {--ranking : Use the separate waterbody ranking candidate}';
    protected $description = 'Show the complete bundled candidate instruction without choosing a model or sending data';

    public function handle(BundledInstructions $bundle, RankingInstructions $ranking, FishInstructions $fish): int
    {
        $task = AiTaskType::tryFrom($this->argument('task'));
        if ($task === null) {
            $this->components->error('Known AI task required.');
            return self::FAILURE;
        }
        try {
            if ($this->option('fish') && $this->option('ranking')) {
                throw new InvalidArgumentException('Choose one candidate profile.');
            }
            if ($this->option('fish') && $task !== AiTaskType::FishRecognition) {
                throw new InvalidArgumentException('Fish recognition task required.');
            }
            if ($this->option('ranking') && $task !== AiTaskType::WaterbodyAnalysis) {
                $this->components->error('Waterbody analysis task required.');
                return self::FAILURE;
            }
            $this->line($this->option('fish') ? $fish->read()->body : ($this->option('ranking') ? $ranking->read()->body : $bundle->read($task)->body));
            return self::SUCCESS;
        } catch (Throwable) {
            $this->components->error('Bundled instructions failed integrity verification.');
            return self::FAILURE;
        }
    }
}
