<?php

declare(strict_types=1);

namespace App\Modules\Tackle;

use App\Shared\Infrastructure\Modules\ModuleServiceProvider;

final class TackleServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->tag([Application\TackleMediaReferences::class], \App\Shared\Contracts\Media\MediaReferenceSource::TAG);
        $this->app->bind(\App\Shared\Contracts\CatalogueAdmin\TackleCatalogueSource::class, Application\TackleCatalogue::class);
        $this->app->tag([Application\Recognition\RecognitionHandler::class], \App\Shared\Contracts\Operations\OperationHandler::TAG);
        $this->app->bind(\App\Shared\Contracts\Tackle\OwnedTackle::class, Application\TackleStore::class);
        $this->app->tag([Application\Sync\TackleSyncEntity::class], \App\Shared\Contracts\Sync\SyncEntity::TAG);
        $this->app->tag([Application\Facts\TackleFacts::class], \App\Shared\Contracts\Recommendation\DailyFactSource::TAG);
        $this->app->tag([Application\Ai\TackleObjectVerifier::class], \App\Shared\Contracts\Ai\AiObjectVerifier::TAG);
    }
}
