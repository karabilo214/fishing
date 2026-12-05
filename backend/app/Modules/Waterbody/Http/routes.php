<?php

declare(strict_types=1);

use App\Modules\Waterbody\Http\Controllers\WaterbodyController;
use Illuminate\Support\Facades\Route;

// Waterbody search is available to guests (roadmap 1.6.11); coordinates are not logged.
Route::middleware('throttle:waterbodies')->group(function (): void {
    Route::get('waterbodies/nearby', [WaterbodyController::class, 'nearby']);
    Route::get('waterbodies/{waterbody}/fish', App\Modules\Waterbody\Http\Controllers\WaterbodyFishController::class);
    Route::get('waterbodies/{waterbody}', [WaterbodyController::class, 'show']);
    Route::get('waterbodies/{waterbody}/depth-observations', [WaterbodyController::class, 'depthObservations']);
    Route::get('waterbodies/{waterbody}/model-depth', [WaterbodyController::class, 'modelDepth']);
    Route::get('waterbodies/{waterbody}/relief/{dataset}/pages', App\Modules\Waterbody\Http\Controllers\ReliefPageController::class);
    Route::get('waterbodies/{waterbody}/relief/{dataset}', App\Modules\Waterbody\Http\Controllers\ReliefSnapshotController::class);
    Route::get('waterbodies/{waterbody}/depths', [WaterbodyController::class, 'depths']);
    Route::get('waterbodies/{waterbody}/depth-grid', [WaterbodyController::class, 'depthGrid']);
    Route::get('waterbodies/{waterbody}/images/{kind}', [WaterbodyController::class, 'image'])->whereIn('kind', ['photo', 'satellite']);
});

// Starts a server-side satellite computation for one waterbody (docs/BATHYMETRY.md).
Route::middleware('throttle:depth-grid-requests')->post('waterbodies/{waterbody}/depth-grid/request', [WaterbodyController::class, 'requestDepthGrid']);

Route::middleware('throttle:depth-grid-requests')->post('waterbodies/{waterbody}/depth-grid/tiles', [WaterbodyController::class, 'depthTiles']);

// A paid provider answers: a tighter limit, and the registry's daily quota on top.
Route::middleware('throttle:routes')->get('waterbodies/{waterbody}/route', [WaterbodyController::class, 'route']);
