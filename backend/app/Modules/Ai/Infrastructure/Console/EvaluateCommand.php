<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Console;

use App\Modules\Ai\Application\Evaluation\EvaluationRunner;
use App\Modules\Ai\Application\Evaluation\RecordedSamples;
use Illuminate\Console\Command;
use Throwable;

final class EvaluateCommand extends Command
{
    protected $signature = 'ai:evaluate {records? : Local recorded responses JSON; omit for bundled synthetic regression} {--baseline= : Local baseline records for a paired comparison}';
    protected $description = 'Run offline AI contract regression or assess pinned recorded responses without provider calls';

    public function handle(EvaluationRunner $runner): int
    {
        try {
            $records = $this->argument('records');
            $baseline = $this->option('baseline');
            if ($records === null) {
                if ($baseline !== null) {
                    $this->components->error('Candidate records required for comparison.');
                    return self::FAILURE;
                }
                $report = $runner->fixtures();
            } elseif (is_string($baseline)) {
                $report = $runner->compare(RecordedSamples::read($baseline), RecordedSamples::read($records));
            } else {
                $report = $runner->recorded(RecordedSamples::read($records));
            }
            $this->line(json_encode($report, JSON_THROW_ON_ERROR | JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES));
            return ($report['mismatches'] ?? 0) === 0 ? self::SUCCESS : self::FAILURE;
        } catch (Throwable) {
            $this->components->error('Evaluation could not be completed. Check the local record format, corpus and exact registry versions. No provider was called.');
            return self::FAILURE;
        }
    }
}
