<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Console;

use App\Modules\Ai\Application\Instructions\BundledInstructions;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Console\Command;
use Throwable;

final class ShowInstructionsCommand extends Command
{
    protected $signature = 'ai:instructions:show {task : Exact task type}';
    protected $description = 'Show the complete bundled candidate instruction without choosing a model or sending data';

    public function handle(BundledInstructions $bundle): int
    {
        $task = AiTaskType::tryFrom($this->argument('task'));
        if ($task === null) {
            $this->components->error('Known AI task required.');
            return self::FAILURE;
        }
        try {
            $this->line($bundle->read($task)->body);
            return self::SUCCESS;
        } catch (Throwable) {
            $this->components->error('Bundled instructions failed integrity verification.');
            return self::FAILURE;
        }
    }
}
