<?php

declare(strict_types=1);

namespace App\Modules\Provider;

use App\Modules\Provider\Application\CachedProviderData;
use App\Modules\Provider\Application\CircuitBreaker;
use App\Modules\Provider\Application\ProviderAdministrationService;
use App\Modules\Provider\Application\ProviderGateway;
use App\Modules\Provider\Application\ProviderJournal;
use App\Modules\Provider\Application\ProviderRegistry;
use App\Modules\Provider\Application\RegisteredDatasetAccess;
use App\Shared\Contracts\DataAdmin\ProviderAdministration;
use App\Shared\Contracts\Providers\ImportedDatasetAccess;
use App\Shared\Contracts\Providers\ProviderCache;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Providers\ProviderCircuit;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Console\Scheduling\Schedule;
use Illuminate\Contracts\Cache\Repository as Cache;
use Illuminate\Contracts\Config\Repository as Config;
use Illuminate\Contracts\Foundation\Application;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\RateLimiter;

/** Registry of external data providers, guarded calls and the shared data cache (roadmap 2.1). */
final class ProviderServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->singleton(CircuitBreaker::class, static function (Application $app): CircuitBreaker {
            $config = $app->make(Config::class);

            return new CircuitBreaker(
                $app->make(Cache::class),
                self::int($config->get('providers.circuit.failure_threshold'), 5),
                self::int($config->get('providers.circuit.window_seconds'), 60),
                self::int($config->get('providers.circuit.cooldown_seconds'), 60),
            );
        });
        $this->app->alias(CircuitBreaker::class, ProviderCircuit::class);
        $this->app->singleton(ImportedDatasetAccess::class, RegisteredDatasetAccess::class);
        $this->app->singleton(ProviderAdministration::class, ProviderAdministrationService::class);
        $this->app->singleton(ProviderCalls::class, static fn(Application $app): ProviderGateway => new ProviderGateway(
            $app->make(ProviderRegistry::class),
            $app->make(CircuitBreaker::class),
            $app->make(ProviderJournal::class),
            self::int($app->make(Config::class)->get('providers.retry_backoff_ms'), 200),
        ));
        $this->app->singleton(ProviderCache::class, static function (Application $app): CachedProviderData {
            $config = $app->make(Config::class);
            $ttls = [];
            $configured = $config->get('providers.cache_ttl');
            foreach (is_array($configured) ? $configured : [] as $type => $seconds) {
                if (is_string($type) && is_int($seconds) && $seconds > 0) {
                    $ttls[$type] = $seconds;
                }
            }

            return new CachedProviderData(
                $app->make(Cache::class),
                $ttls,
                self::int($config->get('providers.dedupe.lock_seconds'), 30),
                self::int($config->get('providers.dedupe.wait_seconds'), 10),
            );
        });
    }

    public function boot(): void
    {
        parent::boot();

        RateLimiter::for('basemaps', static fn(Request $request): Limit => Limit::perMinute(30)->by('basemaps:' . $request->ip()));
        $this->callAfterResolving(Schedule::class, function (Schedule $schedule): void {
            $schedule->call(function (): void {
                $this->app->make(ProviderJournal::class)->prune(
                    self::int($this->app->make(Config::class)->get('providers.journal_retention_days'), 30),
                );
            })->name('prune-provider-requests')->daily()->onOneServer();
        });
    }

    private static function int(mixed $value, int $default): int
    {
        return is_int($value) && $value > 0 ? $value : $default;
    }
}
