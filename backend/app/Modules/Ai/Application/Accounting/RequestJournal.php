<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Accounting;

use App\Shared\Contracts\Ai\AiGenerationResult;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiRequestBusy;
use App\Shared\Contracts\Ai\AiRequestConflict;
use App\Shared\Contracts\Ai\AiRequestIndeterminate;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUsageReport;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\OperationState;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Exceptions\ApiException;
use Closure;
use Illuminate\Contracts\Encryption\DecryptException;
use Illuminate\Contracts\Encryption\Encrypter;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Support\Str;
use JsonException;
use LogicException;
use stdClass;
use Throwable;

/** Durable receipts commit before I/O. No input, prompt or unvalidated response in journal tables. */
final readonly class RequestJournal
{
    public function __construct(private ConnectionInterface $db, private Encrypter $encryption, private OperationState $operations) {}

    /**
     * @param Closure(RequestSession): AiGenerationResult $execute
     * @param Closure(stdClass): AiGenerationResult $replay
     */
    public function run(OperationContext $context, AiTaskType $task, string $inputHash, Closure $execute, Closure $replay): AiGenerationResult
    {
        if ($this->db->transactionLevel() !== 0) {
            throw new LogicException('AI execution must run outside a database transaction.');
        }
        if (! Str::isUuid($context->userId) || ! Str::isUuid($context->operationId)
            || $this->operations->forOwner($context->userId, $context->operationId) === null) {
            throw new AiRequestConflict();
        }
        $lock = 'ai-accounting:' . strtolower($context->operationId);
        $acquired = $this->db->selectOne('SELECT pg_try_advisory_lock(hashtextextended(?, 6)) AS acquired', [$lock], false);
        if (! $acquired instanceof stdClass || ! $acquired->acquired) {
            throw new AiRequestBusy();
        }
        try {
            $row = $this->db->table('ai_requests')->useWritePdo()->where('operation_id', $context->operationId)->first();
            if ($row instanceof stdClass) {
                if ($row->user_id !== strtolower($context->userId) || $row->task_type !== $task->value || $row->input_sha256 !== $inputHash) {
                    throw new AiRequestConflict();
                }
                if ($row->state === 'validated') {
                    return $replay($this->cached(self::text($row->id), $inputHash));
                }
                if ($row->state === 'failed') {
                    throw new ApiException(self::text($row->error_code), self::integer($row->error_status), 'AI request could not be completed');
                }
                $this->indeterminate(self::text($row->id));
                throw new AiRequestIndeterminate();
            }
            if ($this->operations->forOwner($context->userId, $context->operationId) !== OperationStatus::Running) {
                throw new AiRequestConflict();
            }
            $session = new RequestSession((string) Str::uuid(), strtolower($context->operationId));
            $this->db->table('ai_requests')->useWritePdo()->insert([
                'id' => $session->id, 'operation_id' => $session->operationId, 'user_id' => strtolower($context->userId),
                'task_type' => $task->value, 'input_sha256' => $inputHash, 'state' => 'running', 'created_at' => now('UTC'),
            ]);
            try {
                $result = $execute($session);
                $payload = json_encode(['request_id' => $session->id, 'input_sha256' => $inputHash, 'answer' => $result->answer->json(), 'task_version' => $result->taskVersion,
                    'model_key' => $result->modelKey, 'used_fallback' => $result->usedFallback, 'calls' => $result->calls], JSON_THROW_ON_ERROR);
                $ciphertext = $this->encryption->encrypt($payload, false);
                $this->db->transaction(function () use ($session, $ciphertext): void {
                    $this->db->table('ai_request_results')->useWritePdo()->insert(['request_id' => $session->id, 'ciphertext' => $ciphertext, 'created_at' => now('UTC')]);
                    $this->db->table('ai_requests')->useWritePdo()->where('id', $session->id)->update(['state' => 'validated', 'finished_at' => now('UTC')]);
                });
                return $result;
            } catch (ApiException $error) {
                $code = preg_match('/^ai_[a-z_]{1,60}$/D', $error->errorCode) ? $error->errorCode : 'ai_internal_error';
                $this->db->table('ai_requests')->useWritePdo()->where('id', $session->id)->update([
                    'state' => 'failed', 'error_code' => $code, 'error_status' => $error->status, 'finished_at' => now('UTC'),
                ]);
                throw $error;
            } catch (Throwable $error) {
                $this->indeterminate($session->id);
                throw $error;
            }
        } finally {
            $this->db->selectOne('SELECT pg_advisory_unlock(hashtextextended(?, 6))', [$lock], false);
        }
    }

    /** @param array<string, mixed> $snapshot */
    public function plan(RequestSession $request, array $snapshot): void
    {
        $this->db->table('ai_requests')->useWritePdo()->where('id', $request->id)->whereNull('plan_snapshot')
            ->update(['plan_snapshot' => json_encode($snapshot, JSON_THROW_ON_ERROR)]);
    }

    public function startCall(RequestSession $request, int $position, AiModelCall $call): string
    {
        if ($this->db->transactionLevel() !== 0) {
            throw new LogicException('AI call receipt must be committed before transport.');
        }
        $configuration = $call->configuration;
        $id = (string) Str::uuid();
        $this->db->table('ai_provider_calls')->useWritePdo()->insert([
            'id' => $id, 'request_id' => $request->id, 'position' => $position, 'provider' => $configuration->provider,
            'model_key' => $configuration->modelKey, 'remote_model' => $configuration->remoteModel, 'task_version' => $configuration->version,
            'instruction_version' => $configuration->instructionVersion, 'instruction_sha256' => $configuration->instructionSha256,
            'input_contract_version' => $configuration->inputContractVersion, 'output_contract_version' => $configuration->outputContractVersion,
            'max_output_tokens' => $configuration->maxOutputTokens, 'idempotency_key' => $call->idempotencyKey,
            'state' => 'started', 'started_at' => now('UTC'),
        ]);
        return $id;
    }

    /** A committed receipt which is proven never to have reached transport. */
    public function notSent(string $callId): void
    {
        if ($this->db->table('ai_provider_calls')->useWritePdo()->where('id', $callId)->where('state', 'started')->update([
            'state' => 'not_sent', 'failure_code' => 'pre_dispatch_unavailable', 'finished_at' => now('UTC'), 'duration_ms' => 0,
        ]) !== 1) {
            throw new LogicException('Invalid AI pre-transport cancellation.');
        }
    }

    /** Save reported usage even when the output is malformed, refused, truncated or late. */
    public function receipt(string $callId, ?AiUsageReport $usage, ?string $providerRequestId, int $durationMs, bool $transportFailed = false): void
    {
        $this->db->transaction(function () use ($callId, $usage, $providerRequestId, $durationMs, $transportFailed): void {
            $row = $this->db->table('ai_provider_calls')->useWritePdo()->where('id', $callId)->lockForUpdate()->first();
            if (! $row instanceof stdClass || $row->state !== 'started') {
                throw new LogicException('AI call receipt has already been recorded or is missing.');
            }
            $safeId = $providerRequestId !== null && preg_match('/^[a-zA-Z0-9._:-]{1,256}$/D', $providerRequestId) ? $providerRequestId : null;
            foreach ($usage->units ?? [] as $unit) {
                $this->db->table('ai_usage')->insert([
                    'id' => (string) Str::uuid(), 'call_id' => $callId, 'meter' => $unit->meter, 'quantity' => $unit->quantity,
                    'unit' => $unit->unit, 'created_at' => now('UTC'),
                ]);
            }
            $this->db->table('ai_provider_calls')->useWritePdo()->where('id', $callId)->update([
                'state' => $transportFailed ? 'transport_error' : 'received', 'failure_code' => $transportFailed ? 'transport_error' : null,
                'usage_reported' => $usage !== null, 'provider_request_id' => $safeId,
                'cost_amount' => $usage?->cost?->amount, 'cost_currency' => $usage?->cost?->currency,
                'finished_at' => now('UTC'), 'duration_ms' => $durationMs,
            ]);
        });
    }

    public function outcome(string $callId, string $outcome, ?string $failureCode = null): void
    {
        if (! in_array($outcome, ['accepted', 'rejected', 'refused', 'truncated', 'late'], true)
            || ($failureCode !== null && ! in_array($failureCode, ['validation_error', 'provider_refused', 'truncated', 'late_response'], true))) {
            throw new LogicException('Invalid AI call outcome.');
        }
        if ($this->db->table('ai_provider_calls')->useWritePdo()->where('id', $callId)->where('state', 'received')
            ->update(['state' => $outcome, 'failure_code' => $failureCode]) !== 1) {
            throw new LogicException('Invalid AI call state transition.');
        }
    }

    /**
     * Owner-scoped metadata only, never the private cached answer.
     * @return list<stdClass>
     */
    public function forOperation(string $ownerId, string $operationId): array
    {
        if (! Str::isUuid($ownerId) || ! Str::isUuid($operationId)) {
            return [];
        }
        $request = $this->db->table('ai_requests')->useWritePdo()->where('user_id', $ownerId)->where('operation_id', $operationId)->first();
        return $request instanceof stdClass ? array_values($this->db->table('ai_provider_calls')->useWritePdo()->where('request_id', $request->id)->orderBy('position')->get()->all()) : [];
    }

    private function cached(string $requestId, string $inputHash): stdClass
    {
        $ciphertext = $this->db->table('ai_request_results')->useWritePdo()->where('request_id', $requestId)->value('ciphertext');
        try {
            $json = is_string($ciphertext) ? $this->encryption->decrypt($ciphertext, false) : null;
            $payload = is_string($json) ? json_decode($json, flags: JSON_THROW_ON_ERROR) : null;
        } catch (DecryptException|JsonException) {
            $payload = null;
        }
        if (! $payload instanceof stdClass || ($payload->request_id ?? null) !== $requestId || ($payload->input_sha256 ?? null) !== $inputHash
            || ! is_string($payload->answer ?? null) || ! is_string($payload->task_version ?? null)
            || ! is_string($payload->model_key ?? null) || ! is_bool($payload->used_fallback ?? null)
            || ! is_int($payload->calls ?? null) || $payload->calls < 1 || $payload->calls > 2) {
            $this->indeterminate($requestId);
            throw new AiRequestIndeterminate();
        }
        return $payload;
    }

    private function indeterminate(string $requestId): void
    {
        $this->db->transaction(function () use ($requestId): void {
            $this->db->table('ai_provider_calls')->useWritePdo()->where('request_id', $requestId)->where('state', 'started')
                ->update(['state' => 'indeterminate', 'failure_code' => 'unexpected_error']);
            $this->db->table('ai_requests')->useWritePdo()->where('id', $requestId)->update([
                'state' => 'indeterminate', 'error_code' => 'ai_request_indeterminate', 'error_status' => 503, 'finished_at' => now('UTC'),
            ]);
        });
    }

    private static function text(mixed $value): string
    {
        return is_string($value) ? $value : throw new AiRequestIndeterminate();
    }

    private static function integer(mixed $value): int
    {
        return is_int($value) ? $value : throw new AiRequestIndeterminate();
    }
}
