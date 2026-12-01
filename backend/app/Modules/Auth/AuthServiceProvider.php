<?php

declare(strict_types=1);

namespace App\Modules\Auth;

use App\Modules\Auth\Application\AccountDeletion;
use App\Modules\Auth\Application\AccountsService;
use App\Modules\Auth\Application\Ai\AccountObjectVerifier;
use App\Modules\Auth\Application\GoogleIdTokenVerifier;
use App\Modules\Auth\Contracts\Accounts;
use App\Modules\Auth\Domain\Models\AccessToken;
use App\Modules\Auth\Domain\Models\OneTimeCode;
use App\Modules\Auth\Domain\Models\RefreshToken;
use App\Modules\Auth\Http\AccountBootstrapSection;
use App\Modules\Auth\Http\Middleware\EnsureAccountIsActive;
use App\Modules\Auth\Infrastructure\Google\GoogleJwksIdTokenVerifier;
use App\Shared\Contracts\Ai\AiObjectVerifier;
use App\Shared\Contracts\Bootstrap\BootstrapSection;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use App\Shared\Security\ActorKey;
use Carbon\CarbonImmutable;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Console\Scheduling\Schedule;
use Illuminate\Contracts\Cache\Repository as Cache;
use Illuminate\Http\Client\Factory as Http;
use Illuminate\Http\Request;
use Illuminate\Routing\Router;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Validation\Rules\Password;
use Laravel\Sanctum\Sanctum;

final class AuthServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->tag([AccountObjectVerifier::class], AiObjectVerifier::TAG);
        $this->app->scoped(Accounts::class, AccountsService::class);
        $this->app->tag([AccountBootstrapSection::class], BootstrapSection::TAG);

        $this->app->singleton(GoogleIdTokenVerifier::class, function (): GoogleIdTokenVerifier {
            /** @var list<string> $clientIds */
            $clientIds = array_values((array) config('services.google.client_ids', []));
            /** @var list<string> $androidClientIds */
            $androidClientIds = array_values((array) config('services.google.android_client_ids', []));

            return new GoogleJwksIdTokenVerifier(
                $clientIds,
                $this->app->make(Http::class),
                $this->app->make(Cache::class),
                $androidClientIds,
            );
        });
    }

    public function boot(): void
    {
        parent::boot();

        Sanctum::usePersonalAccessTokenModel(AccessToken::class);

        $this->app->make(Router::class)->aliasMiddleware('account.active', EnsureAccountIsActive::class);

        // NIST SP 800-63B: length over composition rules; reject passwords known from breaches.
        Password::defaults(static function (): Password {
            $rule = Password::min(8)->max(128);

            return config('auth.mobile.check_breached_passwords', true) === true ? $rule->uncompromised() : $rule;
        });

        $this->configureRateLimits();
        $this->callAfterResolving(Schedule::class, $this->schedule(...));
    }

    /**
     * Housekeeping: expired credentials are useless and only grow the tables.
     */
    private function schedule(Schedule $schedule): void
    {
        $schedule->command('sanctum:prune-expired', ['--hours' => 24])->daily()->onOneServer();

        $schedule->call(fn() => $this->app->make(AccountDeletion::class)->purgeDue())
            ->name('auth-purge-deleted-accounts')->hourly()->onOneServer();

        $schedule->call(static function (): void {
            $cutoff = CarbonImmutable::now()->subDay();
            // Used refresh tokens are kept until they expire: they are needed to detect replay of a stolen token.
            RefreshToken::query()->where('expires_at', '<', $cutoff)->delete();
            OneTimeCode::query()->where('expires_at', '<', $cutoff)->delete();
        })->name('auth-prune-credentials')->daily()->onOneServer();
    }

    private function configureRateLimits(): void
    {
        $emailKey = static fn(Request $request): string => mb_strtolower((string) $request->string('email')) . '|' . $request->ip();

        RateLimiter::for('auth.login', static fn(Request $request): array => [
            Limit::perMinute(5)->by('login:' . $emailKey($request)),
            Limit::perMinute(20)->by('login-ip:' . $request->ip()),
        ]);

        RateLimiter::for('auth.register', static fn(Request $request): Limit => Limit::perHour(10)->by('register:' . $request->ip()));

        RateLimiter::for('auth.refresh', static fn(Request $request): Limit => Limit::perMinute(30)->by('refresh:' . $request->ip()));

        RateLimiter::for('auth.code-request', static fn(Request $request): array => [
            Limit::perMinutes(10, 3)->by('code-request:' . ($request->user() !== null ? ActorKey::forRequest($request) : $emailKey($request))),
            Limit::perHour(20)->by('code-request-ip:' . $request->ip()),
        ]);

        RateLimiter::for('auth.code-verify', static fn(Request $request): Limit => Limit::perMinute(10)
            ->by('code-verify:' . ($request->user() !== null ? ActorKey::forRequest($request) : $emailKey($request))));
    }
}
