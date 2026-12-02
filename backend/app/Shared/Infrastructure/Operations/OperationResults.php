<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Operations;

use App\Shared\Contracts\Operations\ConfidentialOperation;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Contracts\Encryption\Encrypter;
use LogicException;
use Throwable;

final readonly class OperationResults
{
    public function __construct(private OperationService $operations, private Encrypter $encryption) {}
    /** @return array<string,mixed>|null */
    public function read(Operation $operation): ?array
    {
        $result = $operation->result;
        if ($result === null && $operation->status !== OperationStatus::Succeeded) {
            return null;
        }
        try {
            $handler = $this->operations->handler($operation->type);
        } catch (LogicException) {
            return $result;
        }
        if (! $handler instanceof ConfidentialOperation) {
            return $result;
        }
        if ($operation->status !== OperationStatus::Succeeded || $result === null || array_keys($result) !== ['_private_result_v1'] || ! is_string($result['_private_result_v1'])) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
        try {
            $plain = $this->encryption->decrypt($result['_private_result_v1'], false);
            $decoded = is_string($plain) ? json_decode($plain, true, flags: JSON_THROW_ON_ERROR) : null;
            if (! is_array($decoded)) {
                throw new LogicException('Invalid confidential operation result.');
            }
            /** @var array<string,mixed> $decoded */
            return $handler->deliver(new OperationContext($operation->id, $operation->user_id, $operation->payload), $decoded);
        } catch (ApiException $e) {
            throw $e;
        } catch (Throwable) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
    }
}
