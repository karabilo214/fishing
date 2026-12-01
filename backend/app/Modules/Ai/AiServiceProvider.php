<?php

declare(strict_types=1);

namespace App\Modules\Ai;

use App\Modules\Ai\Application\TaskRegistry;
use App\Modules\Ai\Infrastructure\Console\ImportRegistryCommand;
use App\Modules\Ai\Infrastructure\Console\ListRegistryCommand;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;

final class AiServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->singleton(AiTaskRegistry::class, TaskRegistry::class);
    }

    public function boot(): void
    {
        parent::boot();
        if ($this->app->runningInConsole()) {
            $this->commands([ImportRegistryCommand::class, ListRegistryCommand::class]);
        }
    }
}
