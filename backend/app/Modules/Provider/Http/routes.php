<?php

declare(strict_types=1);

use App\Modules\Provider\Http\Controllers\BasemapController;
use Illuminate\Support\Facades\Route;

// The map is available to guests (roadmap 1.6.11).
Route::middleware('throttle:basemaps')->get('map/basemaps', [BasemapController::class, 'index']);
