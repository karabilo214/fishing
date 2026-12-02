<?php

declare(strict_types=1);

use App\Shared\Exceptions\ApiException;
use App\Shared\Infrastructure\Http\Middleware\AssignRequestId;
use App\Shared\Infrastructure\Http\Middleware\EnsureIdempotency;
use App\Shared\Infrastructure\Http\ProblemDetailsRenderer;
use Illuminate\Cookie\Middleware\AddQueuedCookiesToResponse;
use Illuminate\Cookie\Middleware\EncryptCookies;
use Illuminate\Foundation\Application;
use Illuminate\Foundation\Configuration\Exceptions;
use Illuminate\Foundation\Configuration\Middleware;
use Illuminate\Foundation\Http\Middleware\ValidateCsrfToken;
use Illuminate\Http\Request;
use Illuminate\Routing\Middleware\SubstituteBindings;
use Illuminate\Session\Middleware\StartSession;
use Sentry\Laravel\Integration;

// API-only application: module routes are registered by module service providers.
return Application::configure(basePath: dirname(__DIR__))
    ->withRouting(
        commands: __DIR__ . '/../routes/console.php',
        health: '/up',
    )
    ->withMiddleware(function (Middleware $middleware): void {
        $middleware->prepend(AssignRequestId::class);
        $middleware->throttleApi();
        // Immutable instruction hashes must use the exact submitted bytes, including CRLF and surrounding whitespace.
        $middleware->trimStrings(except: [fn(Request $request): bool => $request->isMethod('POST') && $request->is('admin-api/v1/ai/instructions')]);
        // API only: there is no login page, a guest gets 401 problem details whatever it accepts.
        $middleware->redirectGuestsTo(null);
        $middleware->alias([
            'idempotent' => EnsureIdempotency::class,
        ]);
        // Admin panel API: cookie session + CSRF (X-XSRF-TOKEN header), same origin as the panel.
        $middleware->group('admin', [
            EncryptCookies::class,
            AddQueuedCookiesToResponse::class,
            StartSession::class,
            ValidateCsrfToken::class,
            SubstituteBindings::class,
        ]);
    })
    ->withExceptions(function (Exceptions $exceptions): void {
        $exceptions->shouldRenderJsonWhen(
            fn(Request $request): bool => $request->is('api/*', 'admin-api/*') || $request->expectsJson(),
        );

        $exceptions->render(
            fn(Throwable $e, Request $request) => app(ProblemDetailsRenderer::class)($e, $request),
        );

        // Expected client errors are part of normal operation and are not reported.
        $exceptions->report(fn(ApiException $e): ?bool => $e->status < 500 ? false : null);

        // Reported exceptions go to Sentry when SENTRY_LARAVEL_DSN is set (config/sentry.php).
        Integration::handles($exceptions);
    })->create();
