<?php

declare(strict_types=1);

use App\Modules\Quota\Http\Controllers\QuotaController;
use Illuminate\Support\Facades\Route;

Route::middleware(['auth:sanctum', 'account.active'])->get('quota', [QuotaController::class, 'index']);
