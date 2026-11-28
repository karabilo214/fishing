<?php

declare(strict_types=1);

use App\Shared\Exceptions\ApiException;
use App\Shared\Infrastructure\Http\Middleware\AssignRequestId;
use App\Shared\Infrastructure\Http\Middleware\EnsureIdempotency;
use App\Shared\Infrastructure\Http\ProblemDetailsRenderer;
use Illuminate\Foundation\Application;
use Illuminate\Foundation\Configuration\Exceptions;
use Illuminate\Foundation\Configuration\Middleware;
use Illuminate\Http\Request;

// API-only application: module routes are registered by module service providers.
return Application::configure(basePath: dirname(__DIR__))
    ->withRouting(
        commands: __DIR__ . '/../routes/console.php',
        health: '/up',
    )
    ->withMiddleware(function (Middleware $middleware): void {
        $middleware->prepend(AssignRequestId::class);
        $middleware->throttleApi();
        $middleware->alias([
            'idempotent' => EnsureIdempotency::class,
        ]);
    })
    ->withExceptions(function (Exceptions $exceptions): void {
        $exceptions->shouldRenderJsonWhen(
            fn(Request $request): bool => $request->is('api/*') || $request->expectsJson(),
        );

        $exceptions->render(
            fn(Throwable $e, Request $request) => app(ProblemDetailsRenderer::class)($e, $request),
        );

        // Expected client errors are part of normal operation and are not reported.
        $exceptions->report(fn(ApiException $e): ?bool => $e->status < 500 ? false : null);
    })->create();
