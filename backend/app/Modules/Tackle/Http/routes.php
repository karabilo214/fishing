<?php

declare(strict_types=1);

use App\Modules\Tackle\Http\Controllers\TackleController;
use App\Modules\Tackle\Http\Middleware\PrivateTackleResponses;
use Illuminate\Support\Facades\Route;

Route::get('tackle/category-catalog', App\Modules\Tackle\Http\Controllers\CategoryCatalogueController::class)->middleware('throttle:api');
Route::get('tackle/categories', [TackleController::class, 'categories'])->middleware('throttle:api');
Route::middleware(['auth:sanctum', 'account.active', PrivateTackleResponses::class, 'throttle:api'])->group(function (): void {
    Route::post('tackle/recognize', App\Modules\Tackle\Http\Controllers\TackleRecognitionController::class);
    Route::get('tackle', [TackleController::class, 'index']);
    Route::post('tackle', [TackleController::class, 'store']);
    Route::get('tackle/{tackle}', [TackleController::class, 'show'])->whereUuid('tackle');
    Route::patch('tackle/{tackle}', [TackleController::class, 'update'])->whereUuid('tackle');
    Route::delete('tackle/{tackle}', [TackleController::class, 'destroy'])->whereUuid('tackle');
});
