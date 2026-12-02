<?php

declare(strict_types=1);

namespace App\Modules\Admin;

use App\Modules\Admin\Http\Middleware\AuthenticateAdmin;
use App\Modules\Admin\Http\Middleware\RequireAdminPermission;
use App\Modules\Admin\Infrastructure\Console\CreateAdminCommand;
use App\Modules\Admin\Infrastructure\Console\ResetAdminTwoFactorCommand;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Http\Request;
use Illuminate\Routing\Router;
use Illuminate\Support\Facades\RateLimiter;

/**
 * Admin panel API (spec §28, ADR-0006). Served on the admin panel's own origin under
 * /admin-api/v1 with cookie sessions and CSRF protection, separate from the mobile API.
 */
final class AdminServiceProvider extends ModuleServiceProvider
{
    public const string PREFIX = 'admin-api/v1';

    public function boot(): void
    {
        parent::boot();
        \Dedoc\Scramble\Scramble::registerApi('admin', ['api_path' => 'admin-api/v1', 'export_path' => 'admin-openapi.json'])
            ->withDocumentTransformers(new \App\Shared\Infrastructure\Http\ProblemDetailsDocumentation());

        $router = $this->app->make(Router::class);
        $router->aliasMiddleware('admin.auth', AuthenticateAdmin::class);
        $router->aliasMiddleware('admin.can', RequireAdminPermission::class);

        RateLimiter::for('admin.login', static fn(Request $request): array => [
            Limit::perMinute(5)->by('admin-login:' . mb_strtolower((string) $request->string('email')) . '|' . $request->ip()),
            Limit::perMinute(20)->by('admin-login-ip:' . $request->ip()),
        ]);
        RateLimiter::for('admin.two-factor', static fn(Request $request): Limit => Limit::perMinute(5)->by('admin-2fa:' . $request->session()->getId()));

        if ($this->app->runningInConsole()) {
            $this->commands([CreateAdminCommand::class, ResetAdminTwoFactorCommand::class]);
        }
    }

    protected function routePrefix(): string
    {
        return self::PREFIX;
    }

    protected function routeMiddleware(): array
    {
        return ['admin'];
    }
}
