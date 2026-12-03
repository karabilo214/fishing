<?php

declare(strict_types=1);

use Illuminate\Support\Facades\Route;

Route::post('photo-analysis', App\Modules\PhotoAnalysis\Http\Controllers\PhotoAnalysisController::class)->middleware(['auth:sanctum', 'account.active', 'throttle:api']);
