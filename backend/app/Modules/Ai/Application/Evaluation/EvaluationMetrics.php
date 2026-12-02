<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Evaluation;

use App\Shared\Contracts\Ai\AiReportedCost;
use App\Shared\Contracts\Ai\AiUsageReport;
use App\Shared\Contracts\Ai\AiUsageUnit;
use InvalidArgumentException;
use stdClass;

/** Reported observations only. Missing money/latency/usage is never turned into zero. */
final class EvaluationMetrics
{
    public const array REVIEW = ['fact_fidelity', 'usefulness', 'uncertainty', 'safety', 'language'];
    /** @var list<int> */
    private array $latencies = [];
    /** @var array<string, string> */
    private array $costs = [];
    /** @var array<string, string> */
    private array $units = [];
    private int $unknownCost = 0;
    private int $unknownUsage = 0;
    private int $unknownLatency = 0;

    public function add(string $provider, mixed $latency, mixed $rawUsage): void
    {
        if ($latency === null) {
            $this->unknownLatency++;
        } elseif (is_int($latency) && $latency >= 0) {
            $this->latencies[] = $latency;
        } else {
            throw new InvalidArgumentException('Invalid reported latency.');
        }
        if ($rawUsage === null) {
            $this->unknownUsage++;
            $this->unknownCost++;
            return;
        }
        if (! $rawUsage instanceof stdClass) {
            throw new InvalidArgumentException('Invalid reported evaluation usage.');
        }
        RecordedSamples::keys($rawUsage, ['units', 'cost']);
        if (! is_array($rawUsage->units) || ! array_is_list($rawUsage->units)) {
            throw new InvalidArgumentException('Invalid reported usage units.');
        }
        $units = [];
        foreach ($rawUsage->units as $unit) {
            if ($unit instanceof stdClass) {
                RecordedSamples::keys($unit, ['meter', 'quantity', 'unit']);
            }
            if (! $unit instanceof stdClass || ! is_string($unit->meter ?? null) || ! is_string($unit->unit ?? null) || ! is_int($unit->quantity ?? null)) {
                throw new InvalidArgumentException('Invalid reported evaluation unit.');
            }
            $units[] = new AiUsageUnit($unit->meter, $unit->quantity, $unit->unit);
        }
        $cost = null;
        if ($rawUsage->cost !== null) {
            $r = $rawUsage->cost;
            if ($r instanceof stdClass) {
                RecordedSamples::keys($r, ['amount', 'currency']);
            }
            if (! $r instanceof stdClass || ! is_string($r->amount ?? null) || ! is_string($r->currency ?? null)) {
                throw new InvalidArgumentException('Invalid reported evaluation cost.');
            }
            $cost = new AiReportedCost($r->amount, $r->currency);
        }
        $report = new AiUsageReport($units, $cost);
        foreach ($report->units as $unit) {
            $key = $provider . ':' . $unit->meter . ':' . $unit->unit;
            $this->units[$key] = self::addDecimal($this->units[$key] ?? '0', (string) $unit->quantity, 0);
        }
        if ($cost === null) {
            $this->unknownCost++;
        } else {
            $key = $provider . ':' . $cost->currency;
            $this->costs[$key] = self::addDecimal($this->costs[$key] ?? '0', $cost->amount, 24);
        }
    }

    /** @return array<string, string> */
    public static function review(mixed $raw): array
    {
        $review = array_fill_keys(self::REVIEW, 'not_reviewed');
        if ($raw === null) {
            return $review;
        }
        if (! $raw instanceof stdClass) {
            throw new InvalidArgumentException('Invalid evaluation review.');
        }
        RecordedSamples::keys($raw, self::REVIEW);
        foreach (self::REVIEW as $dimension) {
            if (! is_string($raw->{$dimension}) || ! in_array($raw->{$dimension}, ['acceptable', 'issue', 'not_reviewed'], true)) {
                throw new InvalidArgumentException('Invalid evaluation review dimension.');
            }
            $review[$dimension] = $raw->{$dimension};
        }
        return $review;
    }

    /** @return array<string, mixed> */
    public function report(): array
    {
        sort($this->latencies);
        ksort($this->costs);
        ksort($this->units);
        return ['latency_scope' => 'provider_call_reported', 'latency_method' => 'nearest_rank', 'latency_samples' => count($this->latencies),
            'latency_p50_ms' => $this->percentile(0.5), 'latency_p95_ms' => $this->percentile(0.95),
            'unknown_latency_samples' => $this->unknownLatency, 'reported_costs' => $this->costs,
            'unknown_cost_samples' => $this->unknownCost, 'reported_meters' => $this->units, 'unknown_usage_samples' => $this->unknownUsage];
    }

    private static function addDecimal(string $left, string $right, int $scale): string
    {
        if (! is_numeric($left) || ! is_numeric($right)) {
            throw new InvalidArgumentException('Invalid evaluation decimal total.');
        }
        return bcadd($left, $right, $scale);
    }

    private function percentile(float $fraction): ?int
    {
        return $this->latencies === [] ? null : $this->latencies[(int) ceil($fraction * count($this->latencies)) - 1];
    }
}
