<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Middleware;

use App\Modules\Auth\Domain\AuthErrorCode;
use App\Modules\Auth\Domain\Models\User;
use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/**
 * Alias "account.active". Every business endpoint uses ['auth:sanctum', 'account.active']:
 * the email must be verified (decision of 28.11.2026) and the account must not be blocked.
 */
final class EnsureAccountIsActive
{
    /**
     * @param  Closure(Request): Response  $next
     */
    public function handle(Request $request, Closure $next): Response
    {
        $user = $request->user();

        if ($user instanceof User) {
            if ($user->isBlocked()) {
                throw AuthErrorCode::AccountBlocked->exception();
            }

            if (! $user->hasVerifiedEmail()) {
                throw AuthErrorCode::EmailNotVerified->exception();
            }
        }

        return $next($request);
    }
}
