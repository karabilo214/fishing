<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Operations;

use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Carbon\CarbonImmutable;
use Illuminate\Bus\Queueable;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Bus\Dispatchable;
use Illuminate\Queue\InteractsWithQueue;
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
        $operation = Operation::query()->find($this->operationId);

        // Deleted (e.g. account removed) or already finished by a previous attempt.
        if ($operation === null || $operation->status->isFinished()) {
            return;
        }

        $operation->status = OperationStatus::Running;
        $operation->attempts++;
        $operation->started_at ??= CarbonImmutable::now();
        $operation->save();

        try {
            $result = $operations->handler($operation->type)->handle(
                new OperationContext($operation->id, $operation->user_id, $operation->payload),
            );
        } catch (ApiException $e) {
            $this->finish($operation, OperationStatus::Failed, error: ['code' => $e->errorCode, 'title' => $e->title]);

            return;
        }

        $this->finish($operation, OperationStatus::Succeeded, result: $result);
    }

    /**
     * Called by the queue after the last failed attempt.
     */
    public function failed(?Throwable $exception): void
    {
        $operation = Operation::query()->find($this->operationId);

        if ($operation !== null && ! $operation->status->isFinished()) {
            $this->finish($operation, OperationStatus::Failed, error: [
                'code' => ErrorCode::InternalError->value,
                'title' => ErrorCode::InternalError->title(),
            ]);
        }
    }

    /**
     * @param  array<string, mixed>|null  $result
     * @param  array{code: string, title: string}|null  $error
     */
    private function finish(Operation $operation, OperationStatus $status, ?array $result = null, ?array $error = null): void
    {
        $operation->status = $status;
        $operation->result = $result;
        $operation->error = $error;
        $operation->finished_at = CarbonImmutable::now();
        $operation->save();

        event(new OperationFinished($operation->id, $operation->user_id, $operation->type, $status));
    }
}
