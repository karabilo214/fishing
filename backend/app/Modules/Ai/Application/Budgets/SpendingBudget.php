<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Budgets;

use App\Shared\Contracts\Ai\AiBudgetUnavailable;
use App\Shared\Contracts\Ai\AiReportedCost;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use Carbon\CarbonImmutable;
use Closure;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Support\Str;
use LogicException;
use stdClass;

/** Global monetary exposure, independent of private account journals and user quotas. */
final readonly class SpendingBudget
{
    public function __construct(private ConnectionInterface $db, private BudgetSettings $budgetSettings, private \App\Shared\Contracts\Audit\AuditTrail $audit) {}

    public function reserve(AiTaskConfiguration $configuration): string
    {
        $this->requireAutocommit();
        return $this->db->transaction(function () use ($configuration): string {
            $control = $this->db->table('ai_budget_control')->where('id', 1)->lockForUpdate()->first();
            $effective = $this->budgetSettings->effective($control);
            $settings = $this->settings($effective);
            $estimates = $effective['estimates'] ?? null;
            $estimate = is_array($estimates) ? ($estimates[$configuration->modelKey] ?? null) : null;
            if (! is_array($estimate) || ! is_string($estimate['version'] ?? null)
                || ! preg_match('/^[a-zA-Z0-9._\/-]{1,64}$/D', $estimate['version'])
                || ! $this->amount($estimate['ceiling'] ?? null, true)
                || in_array($configuration->task->value, $settings['disabled_tasks'], true)) {
                throw new AiBudgetUnavailable();
            }
            if ($control === null || $control->stopped || ($control->currency !== null && $control->currency !== $settings['currency'])) {
                throw new AiBudgetUnavailable();
            }
            if ($control->currency === null) {
                $this->db->table('ai_budget_control')->where('id', 1)->update(['currency' => $settings['currency']]);
            }
            $now = CarbonImmutable::now('UTC');
            foreach (['daily' => $now->startOfDay(), 'monthly' => $now->startOfMonth()] as $period => $start) {
                $total = $this->total($settings['currency'], $start);
                $allowed = $this->db->selectOne('SELECT (CAST(? AS numeric) + CAST(? AS numeric) <= CAST(? AS numeric)) AS allowed', [$total, $estimate['ceiling'], $settings[$period]]);
                if (! $allowed instanceof stdClass || $allowed->allowed !== true) {
                    throw new AiBudgetUnavailable();
                }
            }
            $id = (string) Str::uuid();
            $this->db->table('ai_budget_reservations')->insert([
                'id' => $id, 'currency' => $settings['currency'], 'ceiling' => $estimate['ceiling'], 'charged' => $estimate['ceiling'],
                'estimate_version' => $estimate['version'], 'state' => 'held', 'reserved_at' => $now,
            ]);
            return $id;
        });
    }

    /** Missing or mismatched money retains the full exposure; only an explicit cost can release it. */
    public function settle(string $id, ?AiReportedCost $cost): void
    {
        $this->requireAutocommit();
        $this->db->transaction(function () use ($id, $cost): void {
            $this->db->table('ai_budget_control')->where('id', 1)->lockForUpdate()->first();
            $row = $this->db->table('ai_budget_reservations')->where('id', $id)->lockForUpdate()->first();
            if ($row === null) {
                throw new LogicException('Missing AI budget reservation.');
            }
            if ($row->state !== 'held') {
                return;
            }
            $mismatch = $cost !== null && $cost->currency !== $row->currency;
            $this->db->table('ai_budget_reservations')->where('id', $id)->update([
                'state' => $cost === null || $mismatch ? 'uncertain' : 'settled',
                'charged' => $cost === null || $mismatch ? $row->ceiling : $cost->amount,
                'settled_at' => CarbonImmutable::now('UTC'),
            ]);
            $comparison = $cost === null ? null : $this->db->selectOne('SELECT CAST(? AS numeric) > CAST(? AS numeric) AS exceeded', [$cost->amount, $row->ceiling]);
            $overshoot = ! $mismatch && $comparison instanceof stdClass && $comparison->exceeded === true;
            if ($mismatch || $overshoot) {
                $this->db->table('ai_budget_events')->insert(['event' => $mismatch ? 'currency_mismatch' : 'estimate_exceeded', 'created_at' => CarbonImmutable::now('UTC')]);
                $this->db->table('ai_budget_control')->where('id', 1)->update([
                    'control_version' => $this->db->raw('control_version + 1'), 'stopped' => true, 'reason' => $mismatch ? 'currency_mismatch' : 'estimate_exceeded', 'changed_at' => CarbonImmutable::now('UTC'),
                ]);
            }
        });
    }

    /**
     * Only for a proven pre-transport cancellation; never refunds an uncertain provider attempt.
     * @param Closure(): void $recordCancellation Atomic durable proof in the same database transaction.
     */
    public function cancelBeforeDispatch(string $id, Closure $recordCancellation): void
    {
        $this->requireAutocommit();
        $this->db->transaction(function () use ($id, $recordCancellation): void {
            $this->db->table('ai_budget_control')->where('id', 1)->lockForUpdate()->first();
            $row = $this->db->table('ai_budget_reservations')->where('id', $id)->lockForUpdate()->first();
            if ($row === null) {
                throw new LogicException('Missing AI budget reservation.');
            }
            if ($row->state !== 'held') {
                return;
            }
            $recordCancellation();
            $this->db->table('ai_budget_reservations')->where('id', $id)->update([
                'state' => 'settled', 'charged' => '0', 'settled_at' => CarbonImmutable::now('UTC'),
            ]);
        });
    }

    public function stop(bool $stopped, ?int $baseControlVersion = null, ?string $reason = null): void
    {
        $this->requireAutocommit();
        $this->db->transaction(function () use ($stopped, $baseControlVersion, $reason): void {
            $control = $this->db->table('ai_budget_control')->where('id', 1)->lockForUpdate()->first();
            if ($control === null || ($baseControlVersion !== null && $control->control_version !== $baseControlVersion)) {
                throw \App\Shared\Exceptions\ApiException::of(\App\Shared\Exceptions\ErrorCode::Conflict);
            }
            $this->db->table('ai_budget_events')->insert(['event' => $stopped ? 'operator_stop' : 'operator_resume', 'created_at' => CarbonImmutable::now('UTC')]);
            $this->db->table('ai_budget_control')->where('id', 1)->update(['control_version' => $this->db->raw('control_version + 1'), 'stopped' => $stopped, 'reason' => $stopped ? 'operator_stop' : null, 'changed_at' => CarbonImmutable::now('UTC')]);
            if ($reason !== null) {
                $this->audit->record($stopped ? 'admin.ai.budget_stopped' : 'admin.ai.budget_resumed', 'ai_budget_control', '1', ['reason' => $reason, 'base_control_version' => $baseControlVersion]);
            }
        });
    }

    /** @return array<string, mixed> */
    public function status(): array
    {
        $control = $this->db->table('ai_budget_control')->where('id', 1)->first();
        $result = ['control' => $control, 'configured' => false, 'warnings' => []];
        if ($control === null || $control->stopped) {
            $result['warnings'][] = 'emergency_stop';
        }
        try {
            $settings = $this->settings();
        } catch (AiBudgetUnavailable) {
            $result['warnings'][] = 'budget_not_configured';
            return $result;
        }
        $now = CarbonImmutable::now('UTC');
        if ($control !== null && $control->currency !== null && $control->currency !== $settings['currency']) {
            $result['warnings'][] = 'currency_mismatch';
            return $result;
        }
        $result['configured'] = true;
        $result['currency'] = $settings['currency'];
        foreach (['daily' => $now->startOfDay(), 'monthly' => $now->startOfMonth()] as $period => $start) {
            $total = $this->total($settings['currency'], $start);
            $comparison = $this->db->selectOne('SELECT CAST(? AS numeric) >= CAST(? AS numeric) AS exhausted', [$total, $settings[$period]]);
            $result[$period] = ['exposure' => $total, 'limit' => $settings[$period], 'exhausted' => $comparison instanceof stdClass && $comparison->exhausted === true];
            if ($result[$period]['exhausted']) {
                $result['warnings'][] = $period . '_exhausted';
            }
        }
        $result['unresolved'] = $this->db->table('ai_budget_reservations')->whereIn('state', ['held', 'uncertain'])->count();
        if ($result['unresolved'] > 0) {
            $result['warnings'][] = 'unresolved_cost';
        }
        return $result;
    }

    private function total(string $currency, CarbonImmutable $start): string
    {
        $row = $this->db->selectOne('SELECT COALESCE(SUM(charged), 0)::text AS total FROM ai_budget_reservations WHERE currency = ? AND reserved_at >= ?', [$currency, $start]);
        if (! $row instanceof stdClass || ! is_string($row->total)) {
            throw new LogicException('Missing AI budget aggregate.');
        }
        return $row->total;
    }

    /** @param array<string,mixed>|null $effective
     * @return array{currency: string, daily: string, monthly: string, disabled_tasks: list<string>} */
    private function settings(?array $effective = null): array
    {
        $value = $effective ?? $this->budgetSettings->effective();
        if (($value['enabled'] ?? null) !== true || ! is_string($value['currency'] ?? null)
            || ! preg_match('/^[A-Z]{3}$/D', $value['currency']) || ! $this->amount($value['daily'] ?? null)
            || ! $this->amount($value['monthly'] ?? null) || ! is_array($value['disabled_tasks'] ?? null)) {
            throw new AiBudgetUnavailable();
        }
        $tasks = [];
        foreach ($value['disabled_tasks'] as $task) {
            if (! is_string($task) || \App\Shared\Contracts\Ai\AiTaskType::tryFrom($task) === null) {
                throw new AiBudgetUnavailable();
            }
            $tasks[] = $task;
        }
        return ['currency' => $value['currency'], 'daily' => $value['daily'], 'monthly' => $value['monthly'], 'disabled_tasks' => $tasks];
    }

    /** @phpstan-assert-if-true string $value */
    private function amount(mixed $value, bool $positive = false): bool
    {
        return is_string($value) && preg_match('/^(?:0|[1-9][0-9]{0,23})(?:\.[0-9]{1,24})?$/D', $value) === 1
            && (! $positive || preg_match('/[1-9]/', $value) === 1);
    }

    private function requireAutocommit(): void
    {
        if ($this->db->transactionLevel() !== 0) {
            throw new LogicException('AI budget changes require a committed independent transaction.');
        }
    }
}
