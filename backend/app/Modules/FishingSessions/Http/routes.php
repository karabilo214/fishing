<?php

declare(strict_types=1);

use App\Modules\FishingSessions\Http\Controllers\FishingController;
use App\Modules\FishingSessions\Http\Middleware\PrivateFishingResponses;
use Illuminate\Support\Facades\Route;

Route::middleware(['auth:sanctum', 'account.active', PrivateFishingResponses::class, 'throttle:api'])->group(function (): void {
    Route::post('sessions/{session}/no-bite', App\Modules\FishingSessions\Http\Controllers\NoBiteController::class)->whereUuid('session');
    Route::get('sessions', [FishingController::class, 'sessions']);
    Route::get('sessions/active', [FishingController::class, 'active']);
    Route::post('sessions/resolve-active', [FishingController::class, 'resolve']);
    Route::post('sessions', [FishingController::class, 'createSession']);
    Route::get('sessions/{session}', [FishingController::class, 'session'])->whereUuid('session');
    Route::patch('sessions/{session}', [FishingController::class, 'updateSession'])->whereUuid('session');
    Route::post('sessions/{session}/complete', [FishingController::class, 'complete'])->whereUuid('session');
    Route::get('sessions/{session}/events', [FishingController::class, 'events'])->whereUuid('session');
    Route::post('sessions/{session}/events', [FishingController::class, 'createEvent'])->whereUuid('session');
    Route::get('sessions/{session}/events/{event}', [FishingController::class, 'event'])->whereUuid(['session', 'event']);
    Route::patch('sessions/{session}/events/{event}', [FishingController::class, 'updateEvent'])->whereUuid(['session', 'event']);
    Route::delete('sessions/{session}/events/{event}', [FishingController::class, 'deleteEvent'])->whereUuid(['session', 'event']);
    Route::get('sessions/{session}/photos', [FishingController::class, 'photos'])->whereUuid('session');
    Route::post('sessions/{session}/photos', [FishingController::class, 'createPhoto'])->whereUuid('session');
    Route::patch('sessions/{session}/photos/{photo}', [FishingController::class, 'updatePhoto'])->whereUuid(['session', 'photo']);
    Route::delete('sessions/{session}/photos/{photo}', [FishingController::class, 'deletePhoto'])->whereUuid(['session', 'photo']);
    Route::post('catches', [FishingController::class, 'createCatch']);
    Route::get('catches/{catch}', [FishingController::class, 'catch'])->whereUuid('catch');
    Route::patch('catches/{catch}', [FishingController::class, 'updateCatch'])->whereUuid('catch');
    Route::delete('catches/{catch}', [FishingController::class, 'deleteCatch'])->whereUuid('catch');
});
