<?php

declare(strict_types=1);

use App\Modules\Species\Http\SpeciesController;
use Illuminate\Support\Facades\Route;

Route::middleware(['throttle:species-catalog', App\Modules\Species\Http\Middleware\CompressCatalogueJson::class])->withoutMiddleware('throttle:api')->group(function (): void {
    Route::get('species/catalog', [SpeciesController::class,'catalog']);
    Route::get('species', [SpeciesController::class,'index']);
    Route::get('species/{species}', [SpeciesController::class,'show'])->whereUuid('species');
});

Route::post('fish/recognize', App\Modules\Species\Http\Controllers\FishRecognitionController::class)->middleware(['auth:sanctum','account.active','throttle:api']);
