<?php

declare(strict_types=1);

use App\Modules\Media\Http\Controllers\MediaController;
use App\Modules\Media\Http\Middleware\PrivateMediaResponses;
use Illuminate\Support\Facades\Route;

Route::middleware(['auth:sanctum', 'account.active', PrivateMediaResponses::class, 'throttle:api'])->group(function (): void {
    Route::post('media/upload', [MediaController::class, 'upload']);
    Route::get('media', [MediaController::class, 'index']);
    Route::get('media/{media}', [MediaController::class, 'show'])->whereUuid('media');
    Route::get('media/{media}/variants/{variant}', [MediaController::class, 'download'])->whereUuid('media')->whereIn('variant', ['processed', 'thumbnail']);
    Route::delete('media/{media}', [MediaController::class, 'destroy'])->whereUuid('media');
});
