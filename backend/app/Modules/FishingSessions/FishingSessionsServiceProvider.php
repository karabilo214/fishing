<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions;

use App\Shared\Infrastructure\Modules\ModuleServiceProvider;

final class FishingSessionsServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->tag([Application\Sync\SessionSyncEntity::class, Application\Sync\EventSyncEntity::class, Application\Sync\PlacePhotoSyncEntity::class], \App\Shared\Contracts\Sync\SyncEntity::TAG);
        $this->app->tag([Application\FishingMediaReferences::class], \App\Shared\Contracts\Media\MediaReferenceSource::TAG);
    }
}
