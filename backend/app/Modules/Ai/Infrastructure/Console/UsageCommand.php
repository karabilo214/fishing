<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Console;

use App\Modules\Ai\Application\Accounting\UsageSummary;
use DateTimeImmutable;
use DateTimeZone;
use Illuminate\Console\Command;
use Throwable;

final class UsageCommand extends Command
{
    protected $signature = 'ai:usage {from : Inclusive UTC day YYYY-MM-DD} {until : Exclusive UTC day YYYY-MM-DD}';
    protected $description = 'Show AI request, call, meter and reported-cost totals without private request data';

    public function handle(UsageSummary $summary): int
    {
        try {
            $from = DateTimeImmutable::createFromFormat('!Y-m-d', $this->argument('from'), new DateTimeZone('UTC'));
            $until = DateTimeImmutable::createFromFormat('!Y-m-d', $this->argument('until'), new DateTimeZone('UTC'));
            if ($from === false || $until === false || $from->format('Y-m-d') !== $this->argument('from') || $until->format('Y-m-d') !== $this->argument('until')) {
                $this->components->error('Valid UTC calendar days required.');
                return self::FAILURE;
            }
            $this->line(json_encode($summary->between($from, $until), JSON_THROW_ON_ERROR | JSON_PRETTY_PRINT));
            return self::SUCCESS;
        } catch (Throwable) {
            $this->components->error('AI usage summary is unavailable.');
            return self::FAILURE;
        }
    }
}
