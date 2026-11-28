<?php

declare(strict_types=1);

use App\Modules\User\UserServiceProvider;
use App\Providers\AppServiceProvider;

return [
    AppServiceProvider::class,

    // Modules
    UserServiceProvider::class,
];
