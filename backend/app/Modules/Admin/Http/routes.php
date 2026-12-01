<?php

declare(strict_types=1);

use App\Modules\Admin\Http\Controllers\AdminUserController;
use App\Modules\Admin\Http\Controllers\AuditLogController;
use App\Modules\Admin\Http\Controllers\AuthController;
use App\Modules\Admin\Http\Controllers\DataController;
use App\Modules\Admin\Http\Controllers\ProviderController;
use App\Modules\Admin\Http\Controllers\UserController;
use Illuminate\Support\Facades\Route;

// Mounted under /admin-api/v1 with the "admin" middleware group (session + CSRF), see AdminServiceProvider.
Route::prefix('auth')->group(function (): void {
    // Sets the XSRF-TOKEN cookie before the first state-changing request.
    Route::get('csrf', static fn() => response()->noContent());
    Route::post('login', [AuthController::class, 'login'])->middleware('throttle:admin.login');
    Route::get('two-factor/setup', [AuthController::class, 'setup']);
    Route::post('two-factor', [AuthController::class, 'twoFactor'])->middleware('throttle:admin.two-factor');
    Route::post('logout', [AuthController::class, 'logout']);
});

Route::middleware('admin.auth')->group(function (): void {
    Route::get('auth/me', [AuthController::class, 'me']);
    Route::post('auth/password', [AuthController::class, 'changePassword']);

    Route::middleware('admin.can:users.view')->group(function (): void {
        Route::get('users', [UserController::class, 'index']);
        Route::get('users/{user}', [UserController::class, 'show'])->whereUuid('user');
    });
    Route::middleware('admin.can:users.block')->group(function (): void {
        Route::post('users/{user}/block', [UserController::class, 'block'])->whereUuid('user');
        Route::post('users/{user}/unblock', [UserController::class, 'unblock'])->whereUuid('user');
    });

    Route::get('audit-logs', [AuditLogController::class, 'index'])->middleware('admin.can:audit.view');

    Route::middleware('admin.can:data.view')->group(function (): void {
        Route::get('providers', [ProviderController::class, 'index']);
        Route::get('data', [DataController::class, 'index']);
    });
    Route::patch('providers/{provider}', [ProviderController::class, 'update'])->middleware('admin.can:providers.manage');

    Route::middleware('admin.can:admins.manage')->group(function (): void {
        Route::get('admins', [AdminUserController::class, 'index']);
        Route::post('admins', [AdminUserController::class, 'store']);
        Route::patch('admins/{admin}', [AdminUserController::class, 'update'])->whereUuid('admin');
        Route::post('admins/{admin}/reset-two-factor', [AdminUserController::class, 'resetTwoFactor'])->whereUuid('admin');
    });
});
