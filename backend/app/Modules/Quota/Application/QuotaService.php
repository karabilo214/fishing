<?php

declare(strict_types=1);

namespace App\Modules\Quota\Application;

use App\Modules\Quota\Domain\QuotaBalance;
use App\Modules\Quota\Domain\QuotaErrorCode;
use App\Shared\Contracts\Audit\AuditTrail;
use App\Shared\Contracts\Quota\Events\QuotaConsumed;
use App\Shared\Contracts\Quota\Events\QuotaReleased;
use App\Shared\Contracts\Quota\Events\QuotaReserved;
use App\Shared\Contracts\Quota\QuotaCharge;
use App\Shared\Contracts\Quota\QuotaReservation;
use App\Shared\Contracts\Quota\Quotas;
use App\Shared\Contracts\Quota\QuotaState;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Carbon\CarbonImmutable;
use DateTimeImmutable;
use DateTimeZone;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Support\Str;
use InvalidArgumentException;
use stdClass;
use UnexpectedValueException;

/** PostgreSQL is authoritative; no Redis counter or monetary/tariff policy. */
final readonly class QuotaService implements Quotas
{
    public function __construct(private ConnectionInterface $db, private AuditTrail $audit) {}

    /** Explicit, non-overlapping period; the allocation UUID is its retry key. */
    public function allocate(string $id, string $userId, string $resource, int $limit, DateTimeImmutable $start, DateTimeImmutable $end): QuotaBalance
    {
        $id = self::identity($id);
        $userId = self::identity($userId);
        new QuotaCharge($resource, 1);
        self::limit($limit);
        if ($start >= $end) {
            throw new InvalidArgumentException('Invalid quota period.');
        }

        return $this->db->transaction(function () use ($id, $userId, $resource, $limit, $start, $end): QuotaBalance {
            $this->lockResource($userId, $resource);
            $existing = $this->db->table('quota_balances')->where('id', $id)->lockForUpdate()->first();
            if ($existing !== null) {
                $original = $this->db->table('quota_ledger')->where('command_id', $id)->first();
                if (self::text($existing->user_id) !== $userId || self::text($existing->resource) !== $resource
                    || (new DateTimeImmutable(self::text($existing->starts_at)))->format('U.u') !== $start->format('U.u')
                    || (new DateTimeImmutable(self::text($existing->ends_at)))->format('U.u') !== $end->format('U.u')
                    || $original === null || self::integer($original->requested_limit_units) !== $limit) {
                    throw QuotaErrorCode::Conflict->exception();
                }

                return $this->balance($existing);
            }
            if ($this->db->table('quota_balances')->where('user_id', $userId)->where('resource', $resource)
                ->where('starts_at', '<', self::stamp($end))->where('ends_at', '>', self::stamp($start))->exists()) {
                throw QuotaErrorCode::OverlappingPeriod->exception();
            }
            $now = CarbonImmutable::now('UTC');
            $this->db->table('quota_balances')->insert(['id' => $id, 'user_id' => $userId, 'resource' => $resource,
                'limit_units' => $limit, 'starts_at' => self::stamp($start), 'ends_at' => self::stamp($end), 'created_at' => $now, 'updated_at' => $now]);
            $this->ledger($id, null, 'ALLOCATED', limitDelta: $limit, commandId: $id, requestedLimit: $limit);
            $this->audit->record('quota.allocated', 'quota_balance', $id, ['resource' => $resource, 'units' => $limit, 'channel' => 'console']);

            return $this->balance($this->balanceRow($userId, $id));
        }, 3);
    }

    public function setLimit(string $userId, string $id, int $limit, string $commandId): QuotaBalance
    {
        $userId = self::identity($userId);
        $id = self::identity($id);
        $commandId = self::identity($commandId);
        self::limit($limit);

        return $this->db->transaction(function () use ($userId, $id, $limit, $commandId): QuotaBalance {
            $row = $this->balanceRow($userId, $id);
            $prior = $this->db->table('quota_ledger')->where('command_id', $commandId)->first();
            if ($prior !== null) {
                if (self::text($prior->balance_id) !== $id || self::text($prior->event) !== 'LIMIT_CHANGED'
                    || self::integer($prior->requested_limit_units) !== $limit) {
                    throw QuotaErrorCode::Conflict->exception();
                }

                return $this->balance($row);
            }
            if (self::integer($row->reserved_units) + self::integer($row->consumed_units) > $limit) {
                throw QuotaErrorCode::LimitBelowUsage->exception();
            }
            $this->db->table('quota_balances')->where('id', $id)->update(['limit_units' => $limit, 'updated_at' => CarbonImmutable::now('UTC')]);
            $this->ledger($id, null, 'LIMIT_CHANGED', limitDelta: $limit - self::integer($row->limit_units), commandId: $commandId, requestedLimit: $limit);
            $this->audit->record('quota.limit_changed', 'quota_balance', $id, ['units' => $limit, 'channel' => 'console']);

            return $this->balance($this->balanceRow($userId, $id));
        }, 3);
    }

    public function reserve(string $userId, string $operationId, QuotaCharge $charge): QuotaReservation
    {
        $userId = self::identity($userId);
        $operationId = self::identity($operationId);

        return $this->db->transaction(function () use ($userId, $operationId, $charge): QuotaReservation {
            $this->lockOperation($userId, $operationId);
            $existing = $this->reservationRow($userId, $operationId);
            if ($existing !== null) {
                if (self::text($existing->resource) !== $charge->resource || self::integer($existing->units) !== $charge->units) {
                    throw QuotaErrorCode::Conflict->exception();
                }

                return $this->snapshot($existing);
            }
            $this->lockResource($userId, $charge->resource);
            $now = CarbonImmutable::now('UTC');
            $balance = $this->db->table('quota_balances')->where('user_id', $userId)->where('resource', $charge->resource)
                ->where('starts_at', '<=', self::stamp($now))->where('ends_at', '>', self::stamp($now))->lockForUpdate()->first();
            if ($balance === null || $this->balance($balance)->availableUnits() < $charge->units) {
                throw QuotaErrorCode::Exhausted->exception();
            }
            $id = (string) Str::uuid();
            $balanceId = self::text($balance->id);
            $this->db->table('quota_reservations')->insert(['id' => $id, 'operation_id' => $operationId,
                'user_id' => $userId, 'balance_id' => $balanceId, 'resource' => $charge->resource, 'units' => $charge->units,
                'state' => QuotaState::Created->value, 'created_at' => $now, 'updated_at' => $now]);
            $this->ledger($balanceId, $id, QuotaState::Created->value);
            $this->db->table('quota_balances')->where('id', $balanceId)->increment('reserved_units', $charge->units, ['updated_at' => $now]);
            $this->db->table('quota_reservations')->where('id', $id)->update(['state' => QuotaState::Reserved->value]);
            $this->ledger($balanceId, $id, QuotaState::Reserved->value, reservedDelta: $charge->units);
            event(new QuotaReserved($id, $operationId, $userId, $charge->resource, $charge->units));

            return new QuotaReservation($id, $balanceId, $operationId, $charge->resource, $charge->units, QuotaState::Reserved);
        }, 3);
    }

    public function processing(string $userId, string $operationId): QuotaReservation
    {
        return $this->transition($userId, $operationId, QuotaState::Processing);
    }

    public function validated(string $userId, string $operationId): QuotaReservation
    {
        return $this->transition($userId, $operationId, QuotaState::Validated);
    }

    public function commit(string $userId, string $operationId): QuotaReservation
    {
        return $this->transition($userId, $operationId, QuotaState::Committed);
    }

    public function release(string $userId, string $operationId): QuotaReservation
    {
        return $this->transition($userId, $operationId, QuotaState::Released);
    }

    public function reservation(string $userId, string $operationId): ?QuotaReservation
    {
        $userId = self::identity($userId);
        $operationId = self::identity($operationId);
        $row = $this->db->table('quota_reservations')->where('user_id', $userId)->where('operation_id', $operationId)->first();

        return $row === null ? null : $this->snapshot($row);
    }

    /** @return list<QuotaBalance> */
    public function balancesFor(string $userId): array
    {
        $userId = self::identity($userId);
        $now = CarbonImmutable::now('UTC');
        $result = [];
        foreach ($this->db->table('quota_balances')->where('user_id', $userId)->where('starts_at', '<=', self::stamp($now))->where('ends_at', '>', self::stamp($now))->orderBy('resource')->get() as $row) {
            $result[] = $this->balance($row);
        }

        return $result;
    }

    private function transition(string $userId, string $operationId, QuotaState $target): QuotaReservation
    {
        $userId = self::identity($userId);
        $operationId = self::identity($operationId);

        return $this->db->transaction(function () use ($userId, $operationId, $target): QuotaReservation {
            $this->lockOperation($userId, $operationId);
            $row = $this->reservationRow($userId, $operationId) ?? throw ApiException::of(ErrorCode::NotFound);
            $current = $this->snapshot($row);
            if ($current->state === $target) {
                return $current;
            }
            $allowed = match ($target) {
                QuotaState::Processing => [QuotaState::Reserved],
                QuotaState::Validated => [QuotaState::Processing],
                QuotaState::Committed => [QuotaState::Validated],
                QuotaState::Released => [QuotaState::Reserved, QuotaState::Processing, QuotaState::Validated],
                default => [],
            };
            if (! in_array($current->state, $allowed, true)) {
                throw QuotaErrorCode::InvalidState->exception();
            }
            $balance = $this->balanceRow($userId, $current->balanceId);
            $reservedDelta = in_array($target, [QuotaState::Committed, QuotaState::Released], true) ? -$current->units : 0;
            $consumedDelta = $target === QuotaState::Committed ? $current->units : 0;
            $now = CarbonImmutable::now('UTC');
            $this->db->table('quota_balances')->where('id', $current->balanceId)->update([
                'reserved_units' => self::integer($balance->reserved_units) + $reservedDelta,
                'consumed_units' => self::integer($balance->consumed_units) + $consumedDelta, 'updated_at' => $now]);
            $this->db->table('quota_reservations')->where('id', $current->id)->update(['state' => $target->value, 'updated_at' => $now]);
            $this->ledger($current->balanceId, $current->id, $target->value, reservedDelta: $reservedDelta, consumedDelta: $consumedDelta);
            if ($target === QuotaState::Committed) {
                event(new QuotaConsumed($current->id, $operationId, $userId, $current->resource, $current->units));
            } elseif ($target === QuotaState::Released) {
                event(new QuotaReleased($current->id, $operationId, $userId, $current->resource, $current->units));
            }

            return new QuotaReservation($current->id, $current->balanceId, $operationId, $current->resource, $current->units, $target);
        }, 3);
    }

    private function lockOperation(string $userId, string $operationId): void
    {
        if ($this->db->table('operations')->where('id', $operationId)->where('user_id', $userId)->lockForUpdate()->first() === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }
    }

    private function lockResource(string $userId, string $resource): void
    {
        $this->db->select('SELECT pg_advisory_xact_lock(hashtextextended(?, 0))', ['quota:' . $userId . ':' . $resource]);
    }

    private function balanceRow(string $userId, string $id): stdClass
    {
        return $this->db->table('quota_balances')->where('id', $id)->where('user_id', $userId)->lockForUpdate()->first()
            ?? throw ApiException::of(ErrorCode::NotFound);
    }

    private function reservationRow(string $userId, string $operationId): ?stdClass
    {
        return $this->db->table('quota_reservations')->where('user_id', $userId)->where('operation_id', $operationId)->lockForUpdate()->first();
    }

    private function snapshot(stdClass $row): QuotaReservation
    {
        return new QuotaReservation(
            self::text($row->id),
            self::text($row->balance_id),
            self::text($row->operation_id),
            self::text($row->resource),
            self::integer($row->units),
            QuotaState::from(self::text($row->state)),
        );
    }

    private function balance(stdClass $row): QuotaBalance
    {
        $utc = new DateTimeZone('UTC');

        return new QuotaBalance(
            self::text($row->id),
            self::text($row->resource),
            self::integer($row->limit_units),
            self::integer($row->reserved_units),
            self::integer($row->consumed_units),
            (new DateTimeImmutable(self::text($row->starts_at)))->setTimezone($utc),
            (new DateTimeImmutable(self::text($row->ends_at)))->setTimezone($utc),
        );
    }

    private function ledger(
        string $balanceId,
        ?string $reservationId,
        string $event,
        int $limitDelta = 0,
        int $reservedDelta = 0,
        int $consumedDelta = 0,
        ?string $commandId = null,
        ?int $requestedLimit = null,
    ): void {
        $this->db->table('quota_ledger')->insert(['id' => (string) Str::uuid(), 'balance_id' => $balanceId,
            'reservation_id' => $reservationId, 'command_id' => $commandId, 'event' => $event,
            'limit_delta' => $limitDelta, 'reserved_delta' => $reservedDelta, 'consumed_delta' => $consumedDelta,
            'requested_limit_units' => $requestedLimit, 'created_at' => CarbonImmutable::now('UTC')]);
    }

    private static function stamp(DateTimeImmutable $time): string
    {
        return $time->setTimezone(new DateTimeZone('UTC'))->format('Y-m-d H:i:s.uP');
    }

    private static function identity(string $id): string
    {
        if (! Str::isUuid($id)) {
            throw new InvalidArgumentException('Invalid quota identity.');
        }

        return strtolower($id);
    }

    private static function limit(int $limit): void
    {
        if ($limit < 0 || $limit > 2_147_483_647) {
            throw new InvalidArgumentException('Invalid quota limit.');
        }
    }

    private static function text(mixed $value): string
    {
        return is_string($value) ? $value : throw new UnexpectedValueException('Quota text expected.');
    }

    private static function integer(mixed $value): int
    {
        return is_int($value) || (is_string($value) && preg_match('/^-?\d+$/D', $value) === 1)
            ? (int) $value : throw new UnexpectedValueException('Quota integer expected.');
    }
}
