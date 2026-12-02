<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Console;

use App\Modules\Ai\Application\Evaluation\EvaluationRunner;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Console\Command;
use Throwable;

final class ExportEvaluationCommand extends Command
{
    protected $signature = 'ai:evaluate:export {task : Exact task type} {version : Exact registered task version} {--repetitions=1 : Requested samples per case, 1 to 20}';
    protected $description = 'Export synthetic minimized requests for a pinned model/instruction configuration without sending them';

    public function handle(EvaluationRunner $runner): int
    {
        $task = AiTaskType::tryFrom($this->argument('task'));
        $count = $this->option('repetitions');
        if ($task === null || ! is_string($count) || ! preg_match('/^(?:[1-9]|1[0-9]|20)$/D', $count)) {
            $this->components->error('Known task and repetition count 1 to 20 required.');
            return self::FAILURE;
        }
        try {
            $this->line(json_encode($runner->requests($task, $this->argument('version'), (int) $count), JSON_THROW_ON_ERROR | JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES));
            return self::SUCCESS;
        } catch (Throwable) {
            $this->components->error('Synthetic requests could not be exported. Check exact registry and supported disclosure versions. No provider was called.');
            return self::FAILURE;
        }
    }
}
