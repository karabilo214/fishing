<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application\NoBite;

use App\Modules\Auth\Contracts\Accounts;
use App\Shared\Contracts\Ai\AiTaskPlan;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\FishingHistory\ActiveFishingAdvice;
use App\Shared\Contracts\Operations\Operations;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use App\Shared\Infrastructure\Operations\Operation;
use Carbon\CarbonImmutable;
use Illuminate\Contracts\Config\Repository;
use Illuminate\Contracts\Encryption\Encrypter;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Database\QueryException;

final readonly class NoBiteRequests
{
    public function __construct(
        private ActiveFishingAdvice $sessions,
        private NoBiteInputs $inputs,
        private Operations $operations,
        private AiTaskPlan $plan,
        private Accounts $accounts,
        private Repository $config,
        private ConnectionInterface $db,
        private Encrypter $encryption,
    ) {}

    /** @param array<string,mixed> $scope */
    public function start(string $owner, string $session, string $language, string $key, array $scope = []): Operation
    {
        if ($key === '') {
            throw ApiException::of(ErrorCode::IdempotencyKeyRequired);
        }
        if (preg_match('/^[A-Za-z0-9._:-]{8,255}$/D', $key) !== 1) {
            throw ApiException::of(ErrorCode::IdempotencyKeyInvalid);
        }
        $scope = NoBiteScope::normalize($scope);
        $targetSpecies = is_string($scope['target_species'] ?? null) ? $scope['target_species'] : null;
        $digest = NoBiteScope::digest($scope);
        $account = $this->accounts->summary($owner);
        if (!$account->emailVerified || $account->blockedAt !== null || $account->deletionScheduledFor !== null) {
            throw ApiException::of(ErrorCode::Forbidden);
        }
        if ($existing = $this->operations->findRequest($owner, NoBiteHandler::TYPE, $key)) {
            if (($existing->payload['session_id'] ?? null) !== $session || ($existing->payload['language'] ?? null) !== $language || ($existing->payload['context_digest'] ?? null) !== $digest) {
                throw ApiException::of(ErrorCode::IdempotencyKeyReused);
            }
            return $this->operations->start($owner, NoBiteHandler::TYPE, $existing->payload, $key);
        }
        $at = CarbonImmutable::now('UTC')->toDateTimeImmutable();
        $source = $this->sessions->source($owner, $session, $at, $targetSpecies);
        if ($this->config->get('no_bite.enabled') !== true) {
            throw new AiUnavailable();
        }
        foreach ($this->plan->configurations(AiTaskType::NoBiteAnalysis) as $configuration) {
            if ($configuration->inputContractVersion !== ActiveFishingAdvice::INPUT || $configuration->outputContractVersion !== 'ai-output/v2') {
                throw new AiUnavailable();
            }
        }
        $input = $this->inputs->build($owner, $session, $language, $source, $at, $scope);
        try {
            return $this->db->transaction(function () use ($owner, $session, $language, $key, $source, $at, $input, $digest, $targetSpecies): Operation {
                $this->db->table('users')->where('id', $owner)->lockForUpdate()->first();
                if (!$this->sessions->matches($owner, $session, $source['revision'], $at, $source['data'], $targetSpecies)) {
                    throw ApiException::of(ErrorCode::Conflict);
                }
                $operation = $this->operations->start($owner, NoBiteHandler::TYPE, ['session_id' => $session, 'language' => $language, 'source_revision' => $source['revision'], 'context_digest' => $digest,
                    ...($targetSpecies === null ? [] : ['target_species' => $targetSpecies])], $key);
                $this->db->table('no_bite_inputs')->insertOrIgnore(['operation_id' => $operation->id, 'user_id' => $owner,
                    'input_ciphertext' => $this->encryption->encrypt($input, false), 'created_at' => $at]);
                return $operation;
            });
        } catch (QueryException) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
    }
}
