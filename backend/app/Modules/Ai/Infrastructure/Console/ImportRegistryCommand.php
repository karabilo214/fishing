<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Console;

use App\Modules\Ai\Application\TaskRegistry;
use App\Modules\Ai\Domain\RegistryManifest;
use Illuminate\Console\Command;
use Throwable;

final class ImportRegistryCommand extends Command
{
    protected $signature = 'ai:registry:import {file : Local ai-registry/v1 JSON manifest}';
    protected $description = 'Atomically append immutable AI model, instruction and task revisions without activating provider calls';

    public function handle(TaskRegistry $registry): int
    {
        try {
            $file = $this->argument('file');
            if (! is_file($file) || ! is_readable($file) || filesize($file) > 2_000_000) {
                $this->components->error('Readable local AI registry manifest required (maximum 2 MB).');
                return self::FAILURE;
            }
            $json = file_get_contents($file);
            if ($json === false) {
                return self::FAILURE;
            }
            $registry->import(RegistryManifest::fromJson($json));
            $this->components->info('AI registry revisions imported; no provider call or task activation performed.');
            return self::SUCCESS;
        } catch (Throwable) {
            // Do not expose prompt bodies, file contents, connection details or credentials in CLI logs.
            $this->components->error('AI registry import rejected. Check manifest fields, references and immutable versions.');
            return self::FAILURE;
        }
    }
}
