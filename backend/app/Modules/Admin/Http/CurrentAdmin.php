<?php

declare(strict_types=1);

namespace App\Modules\Admin\Http;

use App\Modules\Admin\Domain\Models\AdminUser;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Http\Request;

final class CurrentAdmin
{
    public static function of(Request $request): AdminUser
    {
        $admin = $request->user();

        if (! $admin instanceof AdminUser) {
            throw new AuthenticationException();
        }

        return $admin;
    }
}
