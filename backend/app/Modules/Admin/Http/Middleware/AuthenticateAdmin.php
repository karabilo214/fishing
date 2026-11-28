<?php

declare(strict_types=1);

namespace App\Modules\Admin\Http\Middleware;

use App\Modules\Admin\Application\AdminAuthentication;
use App\Modules\Admin\Domain\Models\AdminUser;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Closure;
use Illuminate\Contracts\Auth\Factory as AuthFactory;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/**
 * Alias "admin.auth": a fully signed-in (password + 2FA), enabled admin.
 */
final readonly class AuthenticateAdmin
{
    public function __construct(private AuthFactory $auth) {}

    /**
     * @param  Closure(Request): Response  $next
     */
    public function handle(Request $request, Closure $next): Response
    {
        $guard = $this->auth->guard(AdminAuthentication::GUARD);
        $admin = $guard->user();

        if (! $admin instanceof AdminUser || $admin->isDisabled() || ! $admin->hasTwoFactor()) {
            $guard->logout();

            throw ApiException::of(ErrorCode::Unauthenticated);
        }

        $request->setUserResolver(static fn(): AdminUser => $admin);

        return $next($request);
    }
}
