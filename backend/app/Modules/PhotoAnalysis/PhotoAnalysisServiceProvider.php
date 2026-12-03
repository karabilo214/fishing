<?php

declare(strict_types=1);

namespace App\Modules\PhotoAnalysis;

use App\Modules\PhotoAnalysis\Application\PhotoAnalysisHandler;
use App\Shared\Contracts\Operations\OperationHandler;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;

final class PhotoAnalysisServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->tag([PhotoAnalysisHandler::class], OperationHandler::TAG);
    }
}
