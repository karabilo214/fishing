<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http;

use App\Modules\Auth\Domain\Models\Device;
use App\Modules\Auth\Domain\Models\User;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Http\Request;

/**
 * Typed access to the authenticated account and device of a request.
 */
final class CurrentSession
{
    public static function user(Request $request): User
    {
        $user = $request->user();

        if (! $user instanceof User) {
            throw new AuthenticationException();
        }

        return $user;
    }

    public static function device(Request $request): Device
    {
        return self::user($request)->currentAccessToken()->device;
    }
}
