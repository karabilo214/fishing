<?php

declare(strict_types=1);

use App\Modules\Auth\AuthServiceProvider;
use App\Providers\AppServiceProvider;
use App\Shared\Infrastructure\SharedServiceProvider;

return [
    AppServiceProvider::class,
    SharedServiceProvider::class,

    // Modules
    AuthServiceProvider::class,
];
