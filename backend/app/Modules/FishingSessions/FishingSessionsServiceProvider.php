<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions;

use App\Shared\Infrastructure\Modules\ModuleServiceProvider;

final class FishingSessionsServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->bind(\App\Shared\Contracts\FishingHistory\ActiveFishingAdvice::class, Application\NoBite\ActiveAdviceSource::class);
        $this->app->tag([Application\NoBite\NoBiteHandler::class], \App\Shared\Contracts\Operations\OperationHandler::TAG);
        $this->app->bind(\App\Shared\Contracts\FishingHistory\PersonalHistory::class, Application\Personalization\RelevantHistory::class);
        $this->app->tag([Application\Personalization\SessionObjectVerifier::class], \App\Shared\Contracts\Ai\AiObjectVerifier::TAG);
        $this->app->tag([Application\Sync\PressureConsentSyncEntity::class, Application\Sync\SessionSyncEntity::class, Application\Sync\EventSyncEntity::class, Application\Sync\PlacePhotoSyncEntity::class], \App\Shared\Contracts\Sync\SyncEntity::TAG);
        $this->app->tag([Application\FishingMediaReferences::class], \App\Shared\Contracts\Media\MediaReferenceSource::TAG);
    }
}
