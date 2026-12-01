<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Console;

use App\Modules\Ai\Application\Budgets\SpendingBudget;
use Illuminate\Console\Command;

final class BudgetCommand extends Command
{
    protected $signature = 'ai:budget {action=status : status, stop or resume}';
    protected $description = 'Inspect global AI exposure or persist an emergency stop independent of queue workers';

    public function handle(SpendingBudget $budget): int
    {
        $action = $this->argument('action');
        if (! in_array($action, ['status', 'stop', 'resume'], true)) {
            $this->components->error('Expected status, stop or resume.');
            return self::FAILURE;
        }
        if ($action !== 'status') {
            $budget->stop($action === 'stop');
        }
        $this->line(json_encode($budget->status(), JSON_THROW_ON_ERROR | JSON_PRETTY_PRINT));
        return self::SUCCESS;
    }
}
