<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Operations;

use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Contracts\Operations\QuotaOperationHandler;
use App\Shared\Contracts\Operations\QuotaResultAccounting;
use App\Shared\Contracts\Quota\Quotas;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Carbon\CarbonImmutable;
use Illuminate\Bus\Queueable;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Bus\Dispatchable;
use Illuminate\Queue\InteractsWithQueue;
use Illuminate\Support\Facades\DB;
use stdClass;
use Throwable;

/**
 * Runs an operation in the queue. Infrastructure failures are retried with backoff;
 * expected failures (ApiException) and exhausted retries mark the operation as failed.
 */
final class RunOperation implements ShouldQueue
{
    use Dispatchable;
    use InteractsWithQueue;
    use Queueable;

    public int $tries = 3;

    /** @var list<int> */
    public array $backoff = [10, 60];

    public function __construct(public readonly string $operationId) {}

    public function handle(OperationService $operations): void
    {
        if (! $this->acquire()) {
            return;
        }
        try {
            $this->perform($operations);
        } finally {
            $this->unlock();
        }
    }

    private function perform(OperationService $operations): void
    {
        $operation = DB::transaction(function (): ?Operation {
            $operation = Operation::query()->lockForUpdate()->find($this->operationId);
            if ($operation === null || $operation->status->isFinished()) {
                return null;
            }
            $quotas = app(Quotas::class);
            if ($quotas->reservation($operation->user_id, $operation->id) !== null) {
                $quotas->processing($operation->user_id, $operation->id);
            }
            $operation->status = OperationStatus::Running;
            $operation->attempts++;
            $operation->started_at ??= CarbonImmutable::now();
            $operation->save();

            return $operation;
        });
        if ($operation === null) {
            return;
        }
        try {
            $handler = $operations->handler($operation->type);
            $context = new OperationContext($operation->id, $operation->user_id, $operation->payload);
            $result = $handler->handle($context);
            if ($handler instanceof QuotaOperationHandler) {
                $result = $handler->validateResult($context, $result);
            }
        } catch (ApiException $e) {
            $this->finish($operation, OperationStatus::Failed, error: ['code' => $e->errorCode, 'title' => $e->title]);

            return;
        }
        $consume = ! $handler instanceof QuotaResultAccounting || $handler->consumesQuota($context, $result);
        $this->finish($operation, OperationStatus::Succeeded, result: $result, consumeQuota: $consume);
    }

    /**
     * Called by the queue after the last failed attempt.
     */
    public function failed(?Throwable $exception): void
    {
        if (! $this->acquire()) {
            return;
        }
        try {
            $this->performFailure();
        } finally {
            $this->unlock();
        }
    }

    private function performFailure(): void
    {
        $operation = Operation::query()->find($this->operationId);

        if ($operation !== null && ! $operation->status->isFinished()) {
            $this->finish($operation, OperationStatus::Failed, error: [
                'code' => ErrorCode::InternalError->value,
                'title' => ErrorCode::InternalError->title(),
            ]);
        }
    }

    /** A session lock suppresses duplicate jobs without holding a transaction over provider I/O. */
    private function acquire(): bool
    {
        $row = DB::connection()->selectOne(
            'SELECT pg_try_advisory_lock(hashtextextended(?, 1)) AS acquired',
            ['operation-run:' . strtolower($this->operationId)],
            false,
        );

        return $row instanceof stdClass && $row->acquired === true;
    }

    private function unlock(): void
    {
        DB::connection()->selectOne(
            'SELECT pg_advisory_unlock(hashtextextended(?, 1))',
            ['operation-run:' . strtolower($this->operationId)],
            false,
        );
    }

    /**
     * @param  array<string, mixed>|null  $result
     * @param  array{code: string, title: string}|null  $error
     */
    private function finish(Operation $operation, OperationStatus $status, ?array $result = null, ?array $error = null, bool $consumeQuota = true): void
    {
        DB::transaction(function () use ($operation, $status, $result, $error, $consumeQuota): void {
            $locked = Operation::query()->lockForUpdate()->find($operation->id);
            if ($locked === null || $locked->status->isFinished()) {
                return; // A delayed failure must never overwrite another attempt's success.
            }
            $quotas = app(Quotas::class);
            if ($quotas->reservation($locked->user_id, $locked->id) !== null) {
                if ($status === OperationStatus::Succeeded && $consumeQuota) {
                    $quotas->validated($locked->user_id, $locked->id);
                    $quotas->commit($locked->user_id, $locked->id);
                } else {
                    $quotas->release($locked->user_id, $locked->id);
                }
            }
            $locked->status = $status;
            $storedResult = $result;
            if ($result !== null && app(OperationService::class)->handler($locked->type) instanceof \App\Shared\Contracts\Operations\ConfidentialOperation) {
                $storedResult = ['_private_result_v1' => app(\Illuminate\Contracts\Encryption\Encrypter::class)->encrypt(json_encode($result, JSON_THROW_ON_ERROR), false)];
            }
            $locked->result = $storedResult;
            $locked->error = $error;
            $locked->finished_at = CarbonImmutable::now();
            $locked->save();
            DB::afterCommit(static fn() => event(new OperationFinished($locked->id, $locked->user_id, $locked->type, $status)));
        });
    }
}
