<?php

declare(strict_types=1);

namespace App\Modules\Quota\Infrastructure\Console;

use App\Modules\Quota\Application\QuotaService;
use DateTimeImmutable;
use Illuminate\Console\Command;
use Throwable;

final class AllocateQuotaCommand extends Command
{
    protected $signature = 'quota:allocate {user : Owner UUID} {resource : Server resource key} {units : Total integer request units} {--id= : Allocation UUID and retry key} {--from= : Inclusive RFC3339 start} {--until= : Exclusive RFC3339 end}';
    protected $description = 'Allocate an explicit quota period without selecting a tariff or default allowance';

    public function handle(QuotaService $quotas): int
    {
        try {
            $units = filter_var($this->argument('units'), FILTER_VALIDATE_INT, ['options' => ['min_range' => 0, 'max_range' => 2_147_483_647]]);
            $id = $this->option('id');
            $from = $this->option('from');
            $until = $this->option('until');
            if ($units === false || ! is_string($id) || ! is_string($from) || ! is_string($until)
                || ! preg_match('/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:Z|[+-]\d\d:\d\d)$/D', $from)
                || ! preg_match('/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:Z|[+-]\d\d:\d\d)$/D', $until)) {
                $this->components->error('Explicit allocation identity, integer limit and RFC3339 period required.');
                return self::FAILURE;
            }
            $start = new DateTimeImmutable($from);
            $end = new DateTimeImmutable($until);
            if ($start->format('Y-m-d\TH:i:sP') !== str_replace('Z', '+00:00', $from)
                || $end->format('Y-m-d\TH:i:sP') !== str_replace('Z', '+00:00', $until)) {
                $this->components->error('Invalid calendar period.');
                return self::FAILURE;
            }
            $balance = $quotas->allocate($id, $this->argument('user'), $this->argument('resource'), $units, $start, $end);
            $this->line($balance->id);
            return self::SUCCESS;
        } catch (Throwable) {
            $this->components->error('Quota allocation rejected.');
            return self::FAILURE;
        }
    }
}
