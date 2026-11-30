<?php

declare(strict_types=1);

use App\Modules\Waterbody\Http\Controllers\WaterbodyController;
use Illuminate\Support\Facades\Route;

// Waterbody search is available to guests (roadmap 1.6.11); coordinates are not logged.
Route::middleware('throttle:waterbodies')->group(function (): void {
    Route::get('waterbodies/nearby', [WaterbodyController::class, 'nearby']);
    Route::get('waterbodies/{waterbody}', [WaterbodyController::class, 'show']);
    Route::get('waterbodies/{waterbody}/depths', [WaterbodyController::class, 'depths']);
});

// A paid provider answers: a tighter limit, and the registry's daily quota on top.
Route::middleware('throttle:routes')->get('waterbodies/{waterbody}/route', [WaterbodyController::class, 'route']);
