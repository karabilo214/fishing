<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Console;

use App\Modules\Ai\Application\Instructions\BundledInstructions;
use App\Modules\Ai\Application\Instructions\RankingInstructions;
use Illuminate\Console\Command;
use Throwable;

final class ExportInstructionsCommand extends Command
{
    protected $signature = 'ai:instructions:export {--ranking : Export the waterbody ranking candidate only}';
    protected $description = 'Export the pinned instructions-only registry manifest without model defaults or routes';

    public function handle(BundledInstructions $bundle, RankingInstructions $ranking): int
    {
        try {
            $this->line(($this->option('ranking') ? $ranking->registryJson() : $bundle->registryJson()));
            return self::SUCCESS;
        } catch (Throwable) {
            $this->components->error('Bundled instructions failed integrity verification.');
            return self::FAILURE;
        }
    }
}
