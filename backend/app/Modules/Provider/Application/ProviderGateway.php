<?php

declare(strict_types=1);

namespace App\Modules\Provider\Application;

use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderCallLimited;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Providers\ProviderKind;
use App\Shared\Contracts\Providers\ProviderResult;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use Closure;
use Illuminate\Support\Sleep;

/**
 * Chooses providers from the registry and calls them with fallback (roadmap 2.1.3–2.1.4).
 *
 * For each candidate in registry order: skip it while its circuit is open or its daily quota
 * is used up; otherwise call it, retrying transient failures up to the provider's attempt
 * limit with a growing pause. The first success wins; when nobody delivers, the caller gets
 * a single ProviderUnavailable.
 */
final readonly class ProviderGateway implements ProviderCalls
{
    public function __construct(
        private ProviderRegistry $registry,
        private CircuitBreaker $circuit,
        private ProviderJournal $journal,
        private int $backoffMs,
    ) {}

    public function call(ProviderKind $kind, GeoPoint $at, string $operation, Closure $call, ?array $only = null): ProviderResult
    {
        $last = null;
        foreach ($this->registry->candidates($kind, $at) as $provider) {
            if ($only !== null && ! in_array($provider->id, $only, true)) {
                continue;
            }
            if ($provider->dailyQuota !== null && $this->journal->requestsToday($provider->id) >= $provider->dailyQuota) {
                $this->journal->record($provider, $operation, ProviderJournal::SKIPPED, 'quota');
                continue;
            }
            if (! $this->circuit->allows($provider->id)) {
                $this->journal->record($provider, $operation, ProviderJournal::SKIPPED, 'circuit_open');
                continue;
            }
            for ($attempt = 1; $attempt <= $provider->maxAttempts; $attempt++) {
                $started = hrtime(true);
                try {
                    $value = $call($provider);
                } catch (ProviderCallLimited $error) {
                    $last = $error;
                    $this->journal->record($provider, $operation, ProviderJournal::SKIPPED, $error->reason->value);
                    break;
                } catch (ProviderUnavailable $error) {
                    $last = $error;
                    $this->journal->record($provider, $operation, ProviderJournal::FAILURE, $error->retryable ? 'transient' : 'error', $attempt, self::elapsed($started), $error::class . ': ' . $error->getMessage());
                    $this->circuit->failure($provider->id);
                    if (! $error->retryable || $attempt === $provider->maxAttempts || $this->circuit->isOpen($provider->id)) {
                        break;
                    }
                    Sleep::for($this->backoffMs * $attempt)->milliseconds();
                    continue;
                }
                $this->journal->record($provider, $operation, ProviderJournal::SUCCESS, null, $attempt, self::elapsed($started));
                $this->circuit->success($provider->id);

                return new ProviderResult($value, $provider);
            }
        }

        throw new ProviderUnavailable("No {$kind->value} provider could deliver.", false, $last);
    }

    private static function elapsed(int|float $started): int
    {
        return (int) round((hrtime(true) - $started) / 1e6);
    }
}
