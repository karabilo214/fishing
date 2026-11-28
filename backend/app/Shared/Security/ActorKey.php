<?php

declare(strict_types=1);

namespace App\Shared\Security;

use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Http\Request;
use UnexpectedValueException;

/**
 * Stable string identity of whoever makes a request: "user:<id>" or "ip:<address>".
 * Used to scope rate limits, idempotency keys and similar per-actor state.
 */
final class ActorKey
{
    public static function identifier(Authenticatable $user): string
    {
        $id = $user->getAuthIdentifier();

        if (! is_string($id) && ! is_int($id)) {
            throw new UnexpectedValueException('Authenticatable identifier must be a string or an integer.');
        }

        return (string) $id;
    }

    public static function forRequest(Request $request): string
    {
        $user = $request->user();

        return $user instanceof Authenticatable
            ? 'user:' . self::identifier($user)
            : 'ip:' . ($request->ip() ?? 'unknown');
    }
}
