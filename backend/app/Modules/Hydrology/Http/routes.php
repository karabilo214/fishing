<?php

declare(strict_types=1);

use App\Modules\Hydrology\Http\Controllers\SurfaceTemperatureController;
use Illuminate\Support\Facades\Route;

Route::get('hydrology/water-temperature', SurfaceTemperatureController::class)->middleware('throttle:hydrology');
