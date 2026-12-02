<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Http;

use Illuminate\Http\Request;

/** Optional binding prevents an in-flight mobile request from switching token owners. */
final class AccountRequestScope
{
    public const string HEADER = 'X-Account-Scope';

    public static function matches(Request $request, string $owner): bool
    {
        $expected = $request->header(self::HEADER);
        return $expected === null || hash_equals(hash('sha256', $owner), $expected);
    }
}
