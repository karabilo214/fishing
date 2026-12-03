<?php

declare(strict_types=1);

use App\Modules\Admin\Http\Controllers\AdminUserController;
use App\Modules\Admin\Http\Controllers\AuditLogController;
use App\Modules\Admin\Http\Controllers\AuthController;
use App\Modules\Admin\Http\Controllers\DataController;
use App\Modules\Admin\Http\Controllers\ProviderController;
use App\Modules\Admin\Http\Controllers\UserController;
use Illuminate\Support\Facades\Route;

// Mounted under /admin-api/v1 with the "admin" middleware group (session + CSRF), see AdminServiceProvider.
Route::prefix('auth')->group(function (): void {
    // Sets the XSRF-TOKEN cookie before the first state-changing request.
    Route::get('csrf', static fn() => response()->noContent());
    Route::post('login', [AuthController::class, 'login'])->middleware('throttle:admin.login');
    Route::get('two-factor/setup', [AuthController::class, 'setup']);
    Route::post('two-factor', [AuthController::class, 'twoFactor'])->middleware('throttle:admin.two-factor');
    Route::post('logout', [AuthController::class, 'logout']);
});

Route::middleware('admin.auth')->group(function (): void {
    Route::prefix('catalogues')->middleware(App\Modules\Admin\Http\Middleware\NoStoreAiResponses::class)->group(function (): void {
        Route::middleware('admin.can:catalogues.view')->group(function (): void {
            Route::get('metadata', [App\Modules\Admin\Http\Controllers\CatalogueController::class,'metadata']);
            Route::get('species', [App\Modules\Admin\Http\Controllers\CatalogueController::class,'species']);
            Route::get('species/{species}', [App\Modules\Admin\Http\Controllers\CatalogueController::class,'speciesDetail'])->whereUuid('species');
            Route::get('drafts', [App\Modules\Admin\Http\Controllers\CatalogueController::class,'drafts']);
            Route::get('drafts/{draft}', [App\Modules\Admin\Http\Controllers\CatalogueController::class,'draft'])->whereUuid('draft');
            Route::get('tackle-categories', [App\Modules\Admin\Http\Controllers\CatalogueController::class,'categories']);
            Route::get('measurement-models', [App\Modules\Admin\Http\Controllers\CatalogueController::class,'models']);
            Route::get('measurement-models/{model}/versions', [App\Modules\Admin\Http\Controllers\CatalogueController::class,'modelVersions'])->whereUuid('model');
        });
        Route::middleware('admin.can:catalogues.manage')->group(function (): void {
            Route::post('species/{species}/drafts', [App\Modules\Admin\Http\Controllers\CatalogueController::class,'createSpecies'])->whereUuid('species')->name('admin.catalogues.species.create');
            Route::post('tackle-categories/drafts', [App\Modules\Admin\Http\Controllers\CatalogueController::class,'createCategories']);
            Route::post('measurement-models/drafts', [App\Modules\Admin\Http\Controllers\CatalogueController::class,'createModel']);
            Route::post('measurement-models/{model}/drafts', [App\Modules\Admin\Http\Controllers\CatalogueController::class,'reviseModel'])->whereUuid('model');
            Route::patch('drafts/{draft}', [App\Modules\Admin\Http\Controllers\CatalogueController::class,'update'])->whereUuid('draft');
            Route::post('drafts/{draft}/publish', [App\Modules\Admin\Http\Controllers\CatalogueController::class,'publish'])->whereUuid('draft')->name('admin.catalogues.publish');
        });
    });

    Route::prefix('ai')->middleware(App\Modules\Admin\Http\Middleware\NoStoreAiResponses::class)->group(function (): void {
        Route::middleware('admin.can:ai.view')->group(function (): void {
            Route::get('metadata', [App\Modules\Admin\Http\Controllers\AiController::class, 'metadata']);
            Route::get('models', [App\Modules\Admin\Http\Controllers\AiController::class, 'models']);
            Route::get('instructions', [App\Modules\Admin\Http\Controllers\AiController::class, 'instructions']);
            Route::get('instructions/show', [App\Modules\Admin\Http\Controllers\AiController::class, 'instruction']);
            Route::get('task-configurations', [App\Modules\Admin\Http\Controllers\AiController::class, 'tasks']);
            Route::get('budget', [App\Modules\Admin\Http\Controllers\AiController::class, 'budget']);
        });
        Route::middleware('admin.can:ai.manage')->group(function (): void {
            Route::post('models', [App\Modules\Admin\Http\Controllers\AiController::class, 'storeModel']);
            Route::post('instructions', [App\Modules\Admin\Http\Controllers\AiController::class, 'storeInstruction']);
            Route::post('task-configurations', [App\Modules\Admin\Http\Controllers\AiController::class, 'storeTask']);
        });
        Route::put('budget', [App\Modules\Admin\Http\Controllers\AiController::class, 'configureBudget'])->middleware('admin.can:ai.budget.manage');
        Route::post('budget/control', [App\Modules\Admin\Http\Controllers\AiController::class, 'controlBudget'])->middleware('admin.can:ai.budget.manage');
        Route::get('usage', [App\Modules\Admin\Http\Controllers\AiController::class, 'usage'])->middleware('admin.can:ai.usage.view');
    });
    Route::get('auth/me', [AuthController::class, 'me']);
    Route::post('auth/password', [AuthController::class, 'changePassword']);

    Route::middleware('admin.can:users.view')->group(function (): void {
        Route::get('users', [UserController::class, 'index']);
        Route::get('users/{user}', [UserController::class, 'show'])->whereUuid('user');
    });
    Route::middleware('admin.can:users.block')->group(function (): void {
        Route::post('users/{user}/block', [UserController::class, 'block'])->whereUuid('user');
        Route::post('users/{user}/unblock', [UserController::class, 'unblock'])->whereUuid('user');
    });

    Route::get('audit-logs', [AuditLogController::class, 'index'])->middleware('admin.can:audit.view');

    Route::middleware('admin.can:data.view')->group(function (): void {
        Route::get('providers', [ProviderController::class, 'index']);
        Route::get('data', [DataController::class, 'index']);
    });
    Route::patch('providers/{provider}', [ProviderController::class, 'update'])->middleware('admin.can:providers.manage');

    Route::middleware('admin.can:admins.manage')->group(function (): void {
        Route::get('admins', [AdminUserController::class, 'index']);
        Route::post('admins', [AdminUserController::class, 'store']);
        Route::patch('admins/{admin}', [AdminUserController::class, 'update'])->whereUuid('admin');
        Route::post('admins/{admin}/reset-two-factor', [AdminUserController::class, 'resetTwoFactor'])->whereUuid('admin');
    });
});
