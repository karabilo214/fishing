<?php

declare(strict_types=1);

use App\Modules\Recommendation\Http\Controllers\RecommendationController;
use Illuminate\Support\Facades\Route;

Route::middleware(['auth:sanctum', 'account.active'])->group(function (): void {
    Route::get('recommendations', [RecommendationController::class, 'index']);
    Route::post('recommendations/generate', [RecommendationController::class, 'generate'])->middleware('idempotent:required');
});
