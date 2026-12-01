<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Console;

use App\Modules\Ai\Application\TaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Console\Command;

final class ListRegistryCommand extends Command
{
    protected $signature = 'ai:registry:list';
    protected $description = 'List all ten supported AI tasks and explicit revisions without displaying instruction bodies';

    public function handle(TaskRegistry $registry): int
    {
        foreach (AiTaskType::cases() as $task) {
            $this->line($task->value);
        }
        $this->table(['Model key', 'Provider', 'Remote model', 'Images', 'Output token ceiling'], $registry->modelRevisions());
        $this->table(['Instruction task', 'Revision', 'SHA-256'], $registry->instructionRevisions());
        $this->table(['Task', 'Revision', 'Model key', 'Instruction revision'], $registry->revisions());
        return self::SUCCESS;
    }
}
