<?php

declare(strict_types=1);

namespace App\Modules\User;

use App\Modules\Auth\Contracts\Events\UserRegistered;
use App\Modules\User\Application\CreateProfileOnRegistration;
use App\Modules\User\Application\Sync\PreferencesSyncEntity;
use App\Modules\User\Application\Sync\ProfileSyncEntity;
use App\Modules\User\Http\ProfileBootstrapSection;
use App\Shared\Contracts\Bootstrap\BootstrapSection;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use Illuminate\Support\Facades\Event;

final class UserServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->tag([ProfileBootstrapSection::class], BootstrapSection::TAG);
        $this->app->tag([ProfileSyncEntity::class, PreferencesSyncEntity::class], SyncEntity::TAG);
    }

    public function boot(): void
    {
        parent::boot();

        Event::listen(UserRegistered::class, CreateProfileOnRegistration::class);
    }
}
