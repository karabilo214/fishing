<?php

declare(strict_types=1);

namespace App\Modules\Admin\Http\Middleware;

use App\Modules\Admin\Domain\Enums\AdminPermission;
use App\Modules\Admin\Domain\Models\AdminUser;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/**
 * Alias "admin.can:<permission>".
 */
final class RequireAdminPermission
{
    /**
     * @param  Closure(Request): Response  $next
     */
    public function handle(Request $request, Closure $next, string $permission): Response
    {
        $admin = $request->user();

        if (! $admin instanceof AdminUser || ! $admin->hasPermission(AdminPermission::from($permission))) {
            throw ApiException::of(ErrorCode::Forbidden);
        }

        return $next($request);
    }
}
