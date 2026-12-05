<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure;

use App\Shared\Contracts\Audit\AuditTrail;
use App\Shared\Contracts\Billing\SubscriptionHistory;
use App\Shared\Contracts\Bootstrap\BootstrapSection;
use App\Shared\Contracts\Health\HealthCheck;
use App\Shared\Contracts\Operations\Operations;
use App\Shared\Contracts\Operations\OperationState;
use App\Shared\Contracts\Workloads\WorkloadMetrics;
use App\Shared\Infrastructure\Audit\DatabaseAuditTrail;
use App\Shared\Infrastructure\Billing\NoSubscriptionHistory;
use App\Shared\Infrastructure\Bootstrap\BootstrapController;
use App\Shared\Infrastructure\Bootstrap\FeatureFlagsSection;
use App\Shared\Infrastructure\Bootstrap\ServerSection;
use App\Shared\Infrastructure\Health\DatabaseHealthCheck;
use App\Shared\Infrastructure\Health\RedisHealthCheck;
use App\Shared\Infrastructure\Health\RunHealthChecks;
use App\Shared\Infrastructure\Http\ProblemDetailsDocumentation;
use App\Shared\Infrastructure\Http\ProblemDetailsRenderer;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use App\Shared\Infrastructure\Operations\DatabaseOperationState;
use App\Shared\Infrastructure\Operations\OperationController;
use App\Shared\Infrastructure\Operations\OperationService;
use App\Shared\Infrastructure\Sync\SyncController;
use App\Shared\Infrastructure\Sync\SyncService;
use App\Shared\Infrastructure\Workloads\AiWorkload;
use App\Shared\Infrastructure\Workloads\WorkloadStatusCommand;
use App\Shared\Security\ActorKey;
use Dedoc\Scramble\Scramble;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Console\Scheduling\Schedule;
use Illuminate\Foundation\Events\DiagnosingHealth;
use Illuminate\Http\Request;
use Illuminate\Log\Context\Repository as ContextRepository;
use Illuminate\Support\Facades\Event;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Facades\Route;
use Illuminate\Support\ServiceProvider;

/**
 * Wires the shared kernel: error rendering, audit trail, health checks, API rate limiting, /bootstrap.
 */
final class SharedServiceProvider extends ServiceProvider
{
    public function register(): void
    {
        $this->app->singleton(Routing\GoogleRoutes::class, static function (\Illuminate\Contracts\Foundation\Application $app): Routing\GoogleRoutes {
            $key = $app->make('config')->get('services.google_maps.server_key');

            return new Routing\GoogleRoutes($app->make(\Illuminate\Http\Client\Factory::class), is_string($key) ? $key : null);
        });

        $this->app->scoped(AuditTrail::class, DatabaseAuditTrail::class);
        $this->app->singleton(OperationService::class);
        $this->app->singleton(OperationState::class, DatabaseOperationState::class);
        $this->app->alias(OperationService::class, Operations::class);
        $this->app->singleton(SyncService::class);
        $this->app->bind(\App\Shared\Contracts\Media\MediaReferences::class, Media\TaggedMediaReferences::class);
        // Replaced by the Billing module (phase 9).
        $this->app->bindIf(SubscriptionHistory::class, NoSubscriptionHistory::class);

        $this->app->singleton(ProblemDetailsRenderer::class, fn(): ProblemDetailsRenderer => new ProblemDetailsRenderer(
            $this->app->make(ContextRepository::class),
            (bool) config('app.debug'),
        ));

        $this->app->tag([DatabaseHealthCheck::class, RedisHealthCheck::class], HealthCheck::TAG);
        $this->app->tag([AiWorkload::class], WorkloadMetrics::TAG);
        $this->app->tag([FeatureFlagsSection::class, ServerSection::class], BootstrapSection::TAG);
    }

    public function boot(): void
    {
        Scramble::afterOpenApiGenerated(new ProblemDetailsDocumentation());
        if ($this->app->runningInConsole()) {
            $this->commands([WorkloadStatusCommand::class]);
        }
        $this->callAfterResolving(Schedule::class, static function (Schedule $schedule): void {
            $schedule->command('workloads:status --warn')->everyFiveMinutes()->withoutOverlapping()->onOneServer();
        });
        Event::listen(DiagnosingHealth::class, RunHealthChecks::class);

        if (! $this->app->routesAreCached()) {
            Route::middleware(['api', 'auth:sanctum', 'account.active'])
                ->prefix(ModuleServiceProvider::API_PREFIX)
                ->group(function (): void {
                    Route::get('bootstrap', BootstrapController::class);
                    Route::get('operations/{operation}', [OperationController::class, 'show'])->whereUuid('operation');
                    Route::post('sync/push', [SyncController::class, 'push']);
                    Route::get('sync/pull', [SyncController::class, 'pull']);
                });
        }

        RateLimiter::for('api', static function (Request $request): Limit {
            $perMinute = config('api.rate_limit.per_minute');

            return Limit::perMinute(is_int($perMinute) ? $perMinute : 120)
                ->by(ActorKey::forRequest($request));
        });
    }
}
