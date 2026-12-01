<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Console;

use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiContractDirection;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Console\Command;

final class ExportContractCommand extends Command
{
    protected $signature = 'ai:contract:export {task : Exact V1 task type} {direction : input or output} {version : Exact contract version}';
    protected $description = 'Export a bundled task-specific JSON Schema without model calls or private data';

    public function handle(AiJsonContracts $contracts): int
    {
        $task = AiTaskType::tryFrom($this->argument('task'));
        $direction = AiContractDirection::tryFrom($this->argument('direction'));
        if ($task === null || $direction === null) {
            $this->components->error('Known AI task and input/output direction required.');
            return self::FAILURE;
        }
        try {
            $this->line($contracts->schema($task, $direction, $this->argument('version')));
            return self::SUCCESS;
        } catch (AiConfigurationUnavailable) {
            $this->components->error('AI contract version is unavailable.');
            return self::FAILURE;
        }
    }
}
