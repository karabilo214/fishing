<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use App\Modules\Waterbody\Application\MeasuredRelief;
use App\Modules\Waterbody\Application\MeasuredReliefSource;
use Illuminate\Console\Command;
use Illuminate\Support\Str;
use InvalidArgumentException;

final class AnalyseMeasuredReliefCommand extends Command
{
    protected $signature = 'bathymetry:analyse-relief {waterbody : Waterbody UUID} {dataset : Registered measured dataset ID} {--scope= : Complete survey scope key} {--list-scopes : List known complete survey groups without calculation}';
    protected $description = 'Read-only interval topology of measured depth zones; no fishing zones or navigation advice';

    public function handle(MeasuredRelief $relief, MeasuredReliefSource $sources): int
    {
        $waterbody = $this->argument('waterbody');
        $dataset = $this->argument('dataset');
        if (!Str::isUuid($waterbody)) {
            $this->components->error('A waterbody UUID and a dataset ID are required.');
            return self::FAILURE;
        }
        try {
            if ($this->option('list-scopes') && $this->option('scope') !== null) {
                throw new InvalidArgumentException('Choose either --scope or --list-scopes.');
            }
            $report = $this->option('list-scopes')
                ? ['waterbody_id' => strtolower($waterbody), 'dataset_id' => $dataset, 'scopes' => $sources->scopes($waterbody, $dataset)]
                : $relief->analyse($waterbody, $dataset, $this->option('scope'));
        } catch (InvalidArgumentException $error) {
            $this->components->error($error->getMessage());
            return self::FAILURE;
        }
        $this->line(json_encode($report, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
        return self::SUCCESS;
    }
}
