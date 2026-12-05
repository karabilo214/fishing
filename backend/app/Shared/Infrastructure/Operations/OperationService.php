<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Operations;

use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\OperationHandler;
use App\Shared\Contracts\Operations\Operations;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Contracts\Operations\QuotaOperationHandler;
use App\Shared\Contracts\Quota\Quotas;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use App\Shared\Infrastructure\Workloads\AiWorkload;
use Illuminate\Contracts\Bus\Dispatcher;
use Illuminate\Contracts\Container\Container;
use Illuminate\Database\Connection;
use InvalidArgumentException;
use LogicException;
use Throwable;

final class OperationService implements Operations
{
    /** @var array<string, OperationHandler>|null */
    private ?array $handlers = null;

    public function __construct(
        private readonly Container $container,
        private readonly Dispatcher $bus,
        private readonly Connection $db,
        private readonly Quotas $quotas,
        private readonly AiWorkload $aiWorkload,
    ) {}

    public function findRequest(string $userId, string $type, string $idempotencyKey): ?Operation
    {
        return Operation::query()->where('user_id', $userId)->where('type', $type)
            ->where('quota_request_key', hash('sha256', $idempotencyKey))->first();
    }

    public function start(string $userId, string $type, array $payload = [], ?string $idempotencyKey = null): Operation
    {
        $handler = $this->handler($type);

        if ($handler instanceof QuotaOperationHandler && $idempotencyKey === null) {
            throw ApiException::of(ErrorCode::IdempotencyKeyRequired);
        }
        if ($idempotencyKey !== null && preg_match('/^[A-Za-z0-9._:-]{8,255}$/D', $idempotencyKey) !== 1) {
            throw ApiException::of(ErrorCode::IdempotencyKeyInvalid);
        }
        $storedKey = $idempotencyKey === null ? null : hash('sha256', $idempotencyKey);
        $fingerprint = $storedKey === null ? null : hash('sha256', json_encode(self::canonical($payload), JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION));

        return $this->db->transaction(function () use ($userId, $type, $payload, $handler, $storedKey, $fingerprint): Operation {
            if ($storedKey !== null) {
                $this->db->select('SELECT pg_advisory_xact_lock(hashtextextended(?, 2))', ['operation-start:' . strtolower($userId) . ':' . $type . ':' . $storedKey]);
                $existing = Operation::query()->where('user_id', $userId)->where('type', $type)->where('quota_request_key', $storedKey)->lockForUpdate()->first();
                if ($existing !== null) {
                    if ($existing->quota_request_hash !== $fingerprint) {
                        throw ApiException::of(ErrorCode::IdempotencyKeyReused);
                    }
                    if (! $existing->status->isFinished()) {
                        // Repair a lost enqueue/ack with the same operation, never a second reservation.
                        $this->enqueue($existing, $handler);
                    }
                    return $existing;
                }
            }
            if ($handler->queue() === 'ai') {
                $this->aiWorkload->admit();
            }
            $attributes = ['user_id' => $userId, 'type' => $type, 'status' => OperationStatus::Pending, 'payload' => $payload];
            if ($storedKey !== null) {
                $attributes['quota_request_key'] = $storedKey;
                $attributes['quota_request_hash'] = $fingerprint;
            }
            $operation = Operation::query()->create($attributes);
            if ($handler instanceof QuotaOperationHandler) {
                $this->quotas->reserve($userId, $operation->id, $handler->quotaCharge(new OperationContext($operation->id, $userId, $payload)));
            }
            $this->enqueue($operation, $handler);
            return $operation;
        }, 3);
    }

    private function enqueue(Operation $operation, OperationHandler $handler): void
    {
        $this->db->afterCommit(function () use ($operation, $handler): void {
            $job = (new RunOperation($operation->id))->onQueue($handler->queue())->beforeCommit();
            try {
                $this->bus->dispatch($job);
            } catch (Throwable $error) {
                // Compensate a known delivery failure; a live worker's session lock protects its result.
                $job->failed($error);
                throw $error;
            }
        });
    }

    private static function canonical(mixed $value): mixed
    {
        if (is_array($value)) {
            foreach ($value as $key => $item) {
                $value[$key] = self::canonical($item);
            }
            if (! array_is_list($value)) {
                ksort($value);
            }
            return $value;
        }
        if ($value !== null && ! is_scalar($value)) {
            throw new InvalidArgumentException('Operation payload must contain JSON scalars and arrays only.');
        }
        return $value;
    }

    public function handler(string $type): OperationHandler
    {
        if ($this->handlers === null) {
            $this->handlers = [];

            /** @var iterable<OperationHandler> $tagged */
            $tagged = $this->container->tagged(OperationHandler::TAG);

            foreach ($tagged as $handler) {
                $this->handlers[$handler->type()] = $handler;
            }
        }

        return $this->handlers[$type] ?? throw new LogicException("No handler for operation type [{$type}].");
    }
}
