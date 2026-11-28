<?php

declare(strict_types=1);

use App\Modules\User\UserServiceProvider;
use App\Providers\AppServiceProvider;
use App\Shared\Infrastructure\SharedServiceProvider;

return [
    AppServiceProvider::class,
    SharedServiceProvider::class,

    // Modules
    UserServiceProvider::class,
];
