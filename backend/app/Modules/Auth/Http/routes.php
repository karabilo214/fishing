<?php

declare(strict_types=1);

use App\Modules\Auth\Http\Controllers\AccountDeletionController;
use App\Modules\Auth\Http\Controllers\DeviceController;
use App\Modules\Auth\Http\Controllers\EmailVerificationController;
use App\Modules\Auth\Http\Controllers\GoogleLoginController;
use App\Modules\Auth\Http\Controllers\LoginController;
use App\Modules\Auth\Http\Controllers\LogoutController;
use App\Modules\Auth\Http\Controllers\PasswordResetController;
use App\Modules\Auth\Http\Controllers\RefreshTokenController;
use App\Modules\Auth\Http\Controllers\RegisterController;
use Illuminate\Support\Facades\Route;

// Endpoints returning tokens are deliberately not idempotent-cached: plain tokens are never stored server-side.
Route::prefix('auth')->group(function (): void {
    Route::post('register', RegisterController::class)->middleware('throttle:auth.register');
    Route::post('login', LoginController::class)->middleware('throttle:auth.login');
    Route::post('google', GoogleLoginController::class)->middleware('throttle:auth.login');
    Route::post('token/refresh', RefreshTokenController::class)->middleware('throttle:auth.refresh');

    Route::post('password/forgot', [PasswordResetController::class, 'forgot'])->middleware('throttle:auth.code-request');
    Route::post('password/reset', [PasswordResetController::class, 'reset'])->middleware('throttle:auth.code-verify');

    Route::middleware('auth:sanctum')->group(function (): void {
        Route::post('logout', LogoutController::class);

        Route::post('email/verify', [EmailVerificationController::class, 'verify'])->middleware('throttle:auth.code-verify');
        Route::post('email/resend', [EmailVerificationController::class, 'resend'])->middleware('throttle:auth.code-request');

        Route::get('devices', [DeviceController::class, 'index']);
        Route::delete('devices/{device}', [DeviceController::class, 'destroy'])->whereUuid('device');

        Route::post('account/deletion/code', [AccountDeletionController::class, 'code'])->middleware('throttle:auth.code-request');
        Route::post('account/deletion', [AccountDeletionController::class, 'confirm'])->middleware('throttle:auth.code-verify');
    });
});
