<?php

declare(strict_types=1);

namespace App\Modules\Ai;

use App\Modules\Ai\Application\JsonContracts;
use App\Modules\Ai\Application\TaskRegistry;
use App\Modules\Ai\Infrastructure\Console\ExportContractCommand;
use App\Modules\Ai\Infrastructure\Console\ImportRegistryCommand;
use App\Modules\Ai\Infrastructure\Console\ListRegistryCommand;
use App\Modules\Ai\Infrastructure\JsonSchema\ContractSchemas;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;

final class AiServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->singleton(AiTaskRegistry::class, TaskRegistry::class);
        $this->app->singleton(ContractSchemas::class, fn(): ContractSchemas => new ContractSchemas($this->modulePath('Resources/schemas')));
        $this->app->singleton(AiJsonContracts::class, JsonContracts::class);
    }

    public function boot(): void
    {
        parent::boot();
        if ($this->app->runningInConsole()) {
            $this->commands([ImportRegistryCommand::class, ListRegistryCommand::class, ExportContractCommand::class]);
        }
    }
}
