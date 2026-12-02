<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Infrastructure\Geoapify;

use App\Shared\Contracts\Providers\ProviderCallLimited;
use App\Shared\Contracts\Providers\ProviderLimitReason;
use Carbon\CarbonImmutable;
use Illuminate\Contracts\Cache\LockProvider;
use Illuminate\Contracts\Cache\Repository;
use Throwable;

/** Distributed, combined account guard: no paid spillover or per-worker rate bursts. */
final readonly class GeoapifyFreeBudget
{
    public function __construct(private Repository $cache, private bool $allowLocalTestStore = false) {}

    public function reserve(): void
    {
        try {
            $this->reserveWithStore();
        } catch (ProviderCallLimited $limited) {
            throw $limited;
        } catch (Throwable) {
            throw new ProviderCallLimited(ProviderLimitReason::BudgetUnavailable);
        }
    }

    private function reserveWithStore(): void
    {
        $store = $this->cache->getStore();
        if (! $store instanceof LockProvider || (! $this->allowLocalTestStore && ! $store instanceof \Illuminate\Cache\RedisStore)) {
            throw new ProviderCallLimited(ProviderLimitReason::BudgetUnavailable);
        }
        $reserved = $store->lock('geoapify:free-budget:lock', 5)->get(function (): bool {
            $now = (float) CarbonImmutable::now('UTC')->format('U.u');
            /** @var list<float> $history */
            $history = $this->cache->get('geoapify:free-budget:attempts', []);
            $history = array_values(array_filter($history, static fn(float $at): bool => $at > $now - 86400));
            $recent = count(array_filter($history, static fn(float $at): bool => $at > $now - 1));
            if (count($history) >= 3000) {
                throw new ProviderCallLimited(ProviderLimitReason::Quota);
            }
            if ($recent >= 5) {
                throw new ProviderCallLimited(ProviderLimitReason::RateLimit);
            }
            $history[] = $now;
            $this->cache->put('geoapify:free-budget:attempts', $history, 86400);

            return true;
        });
        if ($reserved !== true) {
            throw new ProviderCallLimited(ProviderLimitReason::BudgetBusy);
        }
    }
}
