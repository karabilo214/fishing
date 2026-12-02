<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Infrastructure\Geoapify;

use App\Shared\Contracts\Providers\ProviderCallLimited;
use App\Shared\Contracts\Providers\ProviderLimitReason;
use Carbon\CarbonImmutable;
use Closure;
use Illuminate\Contracts\Cache\LockProvider;
use Illuminate\Contracts\Cache\Repository;
use Throwable;

/** Shared rolling credit authority. Routing may overshoot once; no automatic paid upgrade.
 * @phpstan-type Event array{at:float,credits:int,token:string|null}
 * @phpstan-type State array{events:list<Event>,requests:list<float>,pending:array{token:string,at:float}|null,uncertain_until:float|null}
 */
final readonly class GeoapifyFreeBudget
{
    private const string LEDGER = 'geoapify:free-budget:credits-v2';

    public function __construct(private Repository $cache, private bool $allowLocalTestStore = false) {}

    /** A known one-credit operation, including each actual retry. */
    public function reserve(): void
    {
        $this->change(function (array &$state, float $now): void {
            $this->admit($state, $now);
            $state['events'][] = ['at' => $now, 'credits' => 1, 'token' => null];
            $state['requests'][] = $now;
        });
    }

    /** Reserve all remaining credits and exclude every other Geoapify operation. */
    public function reserveRouting(): string
    {
        $token = bin2hex(random_bytes(16));
        $this->change(function (array &$state, float $now) use ($token): void {
            $this->admit($state, $now);
            $remaining = 3000 - array_sum(array_column($state['events'], 'credits'));
            $state['events'][] = ['at' => $now, 'credits' => $remaining, 'token' => $token];
            $state['requests'][] = $now;
            $state['pending'] = ['token' => $token, 'at' => $now];
        });

        return $token;
    }

    /** Null means unknown charge: retain the complete conservative reservation. */
    public function settleRouting(string $token, ?int $credits): void
    {
        $this->change(static function (array &$state, float $now) use ($token, $credits): void {
            if (($state['pending']['token'] ?? null) !== $token) {
                throw new ProviderCallLimited(ProviderLimitReason::BudgetUnavailable);
            }
            foreach ($state['events'] as &$event) {
                if ($event['token'] === $token && $credits !== null) {
                    $event['credits'] = $credits;
                }
            }
            unset($event);
            if ($credits === null) {
                $state['uncertain_until'] = $state['pending']['at'] + 86400;
            }
            $state['pending'] = null;
        });
    }

    /** @param Closure(State&,float):void $mutate */
    private function change(Closure $mutate): void
    {
        try {
            $store = $this->cache->getStore();
            if (! $store instanceof LockProvider || (! $this->allowLocalTestStore && ! $store instanceof \Illuminate\Cache\RedisStore)) {
                throw new ProviderCallLimited(ProviderLimitReason::BudgetUnavailable);
            }
            $changed = $store->lock('geoapify:free-budget:lock', 5)->get(function () use ($mutate): bool {
                $now = (float) CarbonImmutable::now('UTC')->format('U.u');
                /** @var State|null $state */
                $state = $this->cache->get(self::LEDGER);
                if ($state === null) {
                    /** @var list<float> $legacy */
                    $legacy = $this->cache->get('geoapify:free-budget:attempts', []);
                    $state = ['events' => array_map(static fn(float $at): array => ['at' => $at, 'credits' => 1, 'token' => null], $legacy), 'requests' => $legacy, 'pending' => null, 'uncertain_until' => null];
                }
                $state += ['uncertain_until' => null];
                if (($state['uncertain_until'] ?? $now) <= $now) {
                    $state['uncertain_until'] = null;
                }
                $state['events'] = array_values(array_filter($state['events'], static fn(array $event): bool => $event['at'] > $now - 86400));
                $state['requests'] = array_values(array_filter($state['requests'], static fn(float $at): bool => $at > $now - 1));
                if (($state['pending']['at'] ?? $now) <= $now - 86400) {
                    $state['pending'] = null;
                }
                // Save migration/pruning even if admission below refuses this operation.
                $this->cache->put(self::LEDGER, $state, 86400);
                $mutate($state, $now);
                $this->cache->put(self::LEDGER, $state, 86400);

                return true;
            });
            if ($changed !== true) {
                throw new ProviderCallLimited(ProviderLimitReason::BudgetBusy);
            }
        } catch (ProviderCallLimited $limited) {
            throw $limited;
        } catch (Throwable) {
            throw new ProviderCallLimited(ProviderLimitReason::BudgetUnavailable);
        }
    }

    /** @param array{events:list<array{at:float,credits:int,token:string|null}>,requests:list<float>,pending:array{token:string,at:float}|null,uncertain_until:float|null} $state */
    private function admit(array $state, float $now): void
    {
        if ($state['uncertain_until'] !== null && $state['uncertain_until'] > $now) {
            throw new ProviderCallLimited(ProviderLimitReason::Quota);
        }
        if ($state['pending'] !== null) {
            throw new ProviderCallLimited(ProviderLimitReason::BudgetBusy);
        }
        if (array_sum(array_column($state['events'], 'credits')) >= 3000) {
            throw new ProviderCallLimited(ProviderLimitReason::Quota);
        }
        if (count($state['requests']) >= 5) {
            throw new ProviderCallLimited(ProviderLimitReason::RateLimit);
        }
    }
}
