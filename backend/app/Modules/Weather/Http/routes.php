<?php

declare(strict_types=1);

use App\Modules\Weather\Http\Controllers\WeatherController;
use Illuminate\Support\Facades\Route;

// Weather and astronomy are available to guests (roadmap 1.6.11); coordinates are not logged.
Route::middleware('throttle:weather')->group(function (): void {
    Route::get('weather/forecast/window', App\Modules\Weather\Http\Controllers\ForecastWindowController::class);
    Route::get('weather/forecast', [WeatherController::class, 'forecast']);
    Route::get('weather/alerts', [WeatherController::class, 'alerts']);
    Route::get('astronomy', [WeatherController::class, 'astronomy']);
});
