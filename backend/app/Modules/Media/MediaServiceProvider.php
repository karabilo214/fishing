<?php

declare(strict_types=1);

namespace App\Modules\Media;

use App\Modules\Media\Application\MediaStore;
use App\Shared\Contracts\Media\PrivateMedia;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use Illuminate\Console\Scheduling\Schedule;

final class MediaServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->bind(PrivateMedia::class, MediaStore::class);
        $this->app->tag([Application\AiPhotoObjectVerifier::class], \App\Shared\Contracts\Ai\AiObjectVerifier::TAG);
        $this->app->bind(\App\Shared\Contracts\Media\PrivateAiPhotos::class, Application\PrivateAiPhotoService::class);
        $this->app->bind(\App\Shared\Contracts\Media\MediaAttachments::class, MediaStore::class);
        $this->app->tag([Application\Sync\MediaSyncEntity::class], \App\Shared\Contracts\Sync\SyncEntity::TAG);
    }

    public function boot(): void
    {
        parent::boot();

        if ($this->app->runningInConsole()) {
            $this->commands([Infrastructure\Console\RecoverMedia::class]);
        }
        $this->app->afterResolving(Schedule::class, static function (Schedule $schedule): void {
            $schedule->command('media:recover')->everyMinute()->withoutOverlapping()->onOneServer();
        });
    }
}
