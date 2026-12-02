<?php

declare(strict_types=1);

use App\Modules\TripPlanning\Http\Controllers\TripController;
use Illuminate\Support\Facades\Route;

Route::post('trips/places/search', [App\Modules\TripPlanning\Http\Controllers\TripPlacesController::class, 'search'])->middleware('throttle:routes');
Route::post('trips/places/resolve', [App\Modules\TripPlanning\Http\Controllers\TripPlacesController::class, 'resolve'])->middleware('throttle:routes');
Route::post('trips/preview', [TripController::class, 'preview'])->middleware('throttle:routes');
Route::middleware(['auth:sanctum', 'account.active'])->group(function (): void {
    Route::get('trips', [TripController::class, 'index']);
    Route::post('trips', [TripController::class, 'store']);
    Route::get('trips/{trip}', [TripController::class, 'show'])->whereUuid('trip');
    Route::put('trips/{trip}', [TripController::class, 'update'])->whereUuid('trip');
    Route::delete('trips/{trip}', [TripController::class, 'destroy'])->whereUuid('trip');
});
