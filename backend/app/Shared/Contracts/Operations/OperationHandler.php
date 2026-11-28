<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Operations;

use App\Shared\Exceptions\ApiException;

/**
 * Executes one type of asynchronous operation (spec §27).
 * Register implementations with the container tag OperationHandler::TAG.
 *
 * A handler may be retried after an infrastructure failure, so it must be idempotent.
 * Throwing an ApiException fails the operation with that error code (no retry).
 */
interface OperationHandler
{
    public const string TAG = 'operations.handlers';

    /**
     * Unique type, e.g. "ai.daily_recommendation".
     */
    public function type(): string;

    /**
     * Queue to run on (see docs/ARCHITECTURE.md, "Очереди").
     */
    public function queue(): string;

    /**
     * @return array<string, mixed> result returned to the client
     *
     * @throws ApiException
     */
    public function handle(OperationContext $context): array;
}
