<?php

declare(strict_types=1);

namespace App\Modules\Quota\Infrastructure\Console;

use App\Modules\Quota\Application\QuotaService;
use Illuminate\Console\Command;
use Throwable;

final class SetQuotaLimitCommand extends Command
{
    protected $signature = 'quota:set-limit {user : Owner UUID} {balance : Balance UUID} {units : New total integer limit} {--key= : Mutation UUID and retry key}';
    protected $description = 'Set an explicit quota limit without reducing it below committed or reserved usage';

    public function handle(QuotaService $quotas): int
    {
        try {
            $units = filter_var($this->argument('units'), FILTER_VALIDATE_INT, ['options' => ['min_range' => 0, 'max_range' => 2_147_483_647]]);
            $key = $this->option('key');
            if ($units === false || ! is_string($key)) {
                $this->components->error('Integer limit and mutation UUID required.');
                return self::FAILURE;
            }
            $balance = $quotas->setLimit($this->argument('user'), $this->argument('balance'), $units, $key);
            $this->line($balance->id);
            return self::SUCCESS;
        } catch (Throwable) {
            $this->components->error('Quota limit change rejected.');
            return self::FAILURE;
        }
    }
}
