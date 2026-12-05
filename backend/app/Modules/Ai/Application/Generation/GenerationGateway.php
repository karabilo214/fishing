<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Generation;

use App\Modules\Ai\Application\Accounting\RequestJournal;
use App\Modules\Ai\Application\Accounting\RequestSession;
use App\Modules\Ai\Application\Budgets\SpendingBudget;
use App\Modules\Ai\Application\Privacy\InputDisclosure;
use App\Modules\Ai\Application\Validation\FactSnapshot;
use App\Modules\Ai\Application\Validation\ReferenceChecks;
use App\Modules\Ai\Application\Validation\ValidationValues;
use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiContractDirection;
use App\Shared\Contracts\Ai\AiContractViolation;
use App\Shared\Contracts\Ai\AiGeneration;
use App\Shared\Contracts\Ai\AiGenerationResult;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiModelRefused;
use App\Shared\Contracts\Ai\AiModelReplyStatus;
use App\Shared\Contracts\Ai\AiRejectionReason;
use App\Shared\Contracts\Ai\AiResponseRejected;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\Operations\OperationContext;
use Carbon\CarbonImmutable;
use Closure;
use SensitiveParameter;
use stdClass;
use Throwable;

/** At most one primary and one fallback call, both inside one logical user operation. */
final readonly class GenerationGateway implements AiGeneration
{
    /** @var Closure(): float */
    private Closure $clock;

    /** @param (Closure(): float)|null $clock */
    public function __construct(
        private FallbackPolicies $policies,
        private AiTaskRegistry $registry,
        private ModelAdapters $adapters,
        private AiJsonContracts $contracts,
        private AiAnswerValidation $validation,
        private ReferenceChecks $references,
        private RequestJournal $journal,
        private SpendingBudget $budget,
        private InputDisclosure $disclosure,
        ?Closure $clock = null,
        private ?\App\Shared\Contracts\Media\PrivateAiPhotos $photos = null,
        private ?\App\Shared\Contracts\Species\SpeciesCatalogue $species = null,
    ) {
        $this->clock = $clock ?? static fn(): float => (float) hrtime(true) / 1e9;
    }

    public function generate(AiTaskType $task, OperationContext $context, #[SensitiveParameter] string $inputJson, array $zoneIds = []): AiGenerationResult
    {
        return $this->journal->run(
            $context,
            $task,
            hash('sha256', $inputJson),
            fn(RequestSession $request): AiGenerationResult => $this->perform($task, $context, $inputJson, $zoneIds, $request),
            function (stdClass $cached) use ($task, $context, $inputJson, $zoneIds): AiGenerationResult {
                $configuration = $this->registry->resolve($task, ValidationValues::text($cached->task_version));
                if (VisionContracts::disclosure($configuration) !== null) {
                    $this->images($context, $inputJson);
                }
                $checked = $this->validation->validate($configuration, $context, $inputJson, ValidationValues::text($cached->answer), $zoneIds);
                if (! is_bool($cached->used_fallback) || ! is_int($cached->calls)) {
                    throw new \App\Shared\Contracts\Ai\AiRequestIndeterminate();
                }
                return new AiGenerationResult($checked, $configuration->version, $configuration->modelKey, $cached->used_fallback, $cached->calls, true);
            },
        );
    }

    /** @param list<string> $zoneIds */
    private function perform(AiTaskType $task, OperationContext $context, string $inputJson, array $zoneIds, RequestSession $request): AiGenerationResult
    {
        $started = ($this->clock)();
        $policy = $this->policies->for($task);
        try {
            $primary = $this->registry->resolve($task, $policy->primaryVersion);
            $candidates = [$primary];
            if ($policy->fallbackVersion !== null) {
                $fallback = $this->registry->resolve($task, $policy->fallbackVersion);
                if ($fallback->inputContractVersion !== $primary->inputContractVersion || $fallback->outputContractVersion !== $primary->outputContractVersion
                    || ($fallback->provider === $primary->provider && $fallback->remoteModel === $primary->remoteModel)) {
                    throw new AiUnavailable();
                }
                $candidates[] = $fallback;
            }
        } catch (AiConfigurationUnavailable) {
            throw new AiUnavailable();
        }
        $rankingInput = $primary->inputContractVersion === 'ai-ranking-input/v1';
        $rankingOutput = $primary->outputContractVersion === 'ai-ranking-output/v1';
        $visionVersion = VisionContracts::disclosure($primary);
        $vision = $visionVersion !== null;
        if ($rankingInput !== $rankingOutput || ($rankingInput && $task !== AiTaskType::WaterbodyAnalysis)
            || (! $rankingInput && ! $vision && $primary->outputContractVersion !== 'ai-output/v2')) {
            throw new AiUnavailable();
        }
        $this->journal->plan($request, [
            'disclosure_version' => $primary->inputContractVersion === \App\Shared\Contracts\FishingHistory\ActiveFishingAdvice::INPUT ? InputDisclosure::NO_BITE_VERSION : ($vision ? $visionVersion : ($primary->inputContractVersion === \App\Shared\Contracts\FishingHistory\PersonalHistory::INPUT_VERSION ? InputDisclosure::HISTORY_VERSION : ($primary->inputContractVersion === 'ai-ranking-input/v1' ? InputDisclosure::RANKING_VERSION : InputDisclosure::VERSION))),
            'attempt_timeout_seconds' => $policy->attemptTimeoutSeconds, 'total_timeout_seconds' => $policy->totalTimeoutSeconds,
            'candidates' => array_map(fn(AiTaskConfiguration $c): array => [
                'adapter_revision' => $this->adapters->configurationRevision($c),
                'task_version' => $c->version, 'model_key' => $c->modelKey, 'provider' => $c->provider, 'remote_model' => $c->remoteModel,
                'instruction_version' => $c->instructionVersion, 'instruction_sha256' => $c->instructionSha256,
                'input_contract_version' => $c->inputContractVersion, 'output_contract_version' => $c->outputContractVersion,
                'max_output_tokens' => $c->maxOutputTokens,
            ], $candidates),
        ]);
        $deadline = $started + $policy->totalTimeoutSeconds;
        $calls = 0;
        foreach ($candidates as $index => $configuration) {
            $input = $this->preflight($configuration, $context, $inputJson, $zoneIds);
            $disclosure = $this->disclosure->prepare($input);
            $remaining = $deadline - ($this->clock)();
            if ($remaining <= 0) {
                throw new AiUnavailable();
            }
            $adapter = $this->adapters->for($configuration->provider);
            if ($adapter === null || ($input->photos !== [] && (! $configuration->acceptsImages || ! $adapter instanceof \App\Shared\Contracts\Ai\AiVisionAdapter))) {
                continue;
            }
            $images = $vision ? $this->images($context, $inputJson) : [];
            $reservation = $this->budget->reserve($configuration);
            $remaining = $deadline - ($this->clock)();
            if ($remaining <= 0) {
                // No call receipt exists yet, and transport has not been entered.
                $this->budget->cancelBeforeDispatch($reservation, static function (): void {});
                throw new AiUnavailable();
            }
            $call = new AiModelCall(
                $configuration,
                $disclosure->json,
                $disclosure->outputSchema($this->contracts->schema($task, AiContractDirection::Output, $configuration->outputContractVersion)),
                min((float) $policy->attemptTimeoutSeconds, $remaining),
                hash('sha256', $context->operationId . ':' . $configuration->version . ':' . $configuration->modelKey . ':' . hash('sha256', $inputJson)),
                $images,
            );
            $callId = $this->journal->startCall($request, $index + 1, $call);
            $calls++;
            if ($vision) {
                try {
                    // No database or journal work belongs between this fresh receipt check and transport.
                    $this->preflight($configuration, $context, $inputJson, $zoneIds);
                    $this->images($context, $inputJson);
                    $remaining = $deadline - ($this->clock)();
                    if ($remaining <= 0) {
                        throw new AiUnavailable();
                    }
                    $call = new AiModelCall(
                        $configuration,
                        $disclosure->json,
                        $call->outputSchema,
                        min((float) $policy->attemptTimeoutSeconds, $remaining),
                        $call->idempotencyKey,
                        $images,
                    );
                } catch (Throwable $error) {
                    $this->budget->cancelBeforeDispatch($reservation, fn() => $this->journal->notSent($callId));
                    if ($error instanceof \App\Shared\Exceptions\ApiException) {
                        throw $error;
                    }
                    throw new AiUnavailable();
                }
            }
            $callStarted = ($this->clock)();
            try {
                $reply = $adapter->generate($call);
            } catch (AiCallFailure $failure) {
                if (! $failure->dispatched) {
                    $this->budget->cancelBeforeDispatch($reservation, fn() => $this->journal->notSent($callId));
                    $calls--;
                    if ($failure->allowFallback) {
                        continue;
                    }
                    throw new AiUnavailable();
                }
                $this->journal->receipt($callId, $failure->usage, $failure->providerRequestId, $this->duration($callStarted), true);
                $this->budget->settle($reservation, $failure->usage?->cost);
                if (! $failure->allowFallback || ($vision && $failure->ambiguous)) {
                    throw new AiUnavailable();
                }
                continue;
            }
            $this->journal->receipt($callId, $reply->usage, $reply->providerRequestId, $this->duration($callStarted));
            $this->budget->settle($reservation, $reply->usage?->cost);
            if (($this->clock)() >= $deadline) {
                $this->journal->outcome($callId, 'late', 'late_response');
                throw new AiUnavailable();
            }
            if ($reply->status === AiModelReplyStatus::Refused) {
                $this->journal->outcome($callId, 'refused', 'provider_refused');
                throw new AiModelRefused();
            }
            if (($this->clock)() - $callStarted >= $call->timeoutSeconds || $reply->status === AiModelReplyStatus::Truncated) {
                $truncated = $reply->status === AiModelReplyStatus::Truncated;
                $this->journal->outcome($callId, $truncated ? 'truncated' : 'late', $truncated ? 'truncated' : 'late_response');
                continue;
            }
            try {
                $checked = $this->validation->validate($configuration, $context, $inputJson, $disclosure->restore($reply->json), $zoneIds);
            } catch (AiResponseRejected $error) {
                $this->journal->outcome($callId, 'rejected', 'validation_error');
                if (! in_array($error->reason, [AiRejectionReason::Structure, AiRejectionReason::Facts, AiRejectionReason::Source], true)) {
                    throw $error;
                }
                continue;
            }
            if (($this->clock)() >= $deadline) {
                $this->journal->outcome($callId, 'late', 'late_response');
                throw new AiUnavailable();
            }
            $this->journal->outcome($callId, 'accepted');
            return new AiGenerationResult($checked, $configuration->version, $configuration->modelKey, $index > 0, $calls);
        }
        throw new AiUnavailable();
    }

    /** @return list<\App\Shared\Contracts\Ai\AiModelImage> */
    private function images(OperationContext $context, string $inputJson): array
    {
        $input = json_decode($inputJson, flags: JSON_THROW_ON_ERROR);
        if (! $input instanceof stdClass || ! is_array($input->photos ?? null)) {
            throw new AiUnavailable();
        }
        if (($input->schema_version ?? null) === 'ai-fish-recognition-input/v1') {
            $version = $context->payload['catalogue_version'] ?? null;
            if (!is_string($version) || $this->species === null) {
                throw new AiUnavailable();
            }
            $this->species->findScientificName('', $version);
        }
        if (($input->schema_version ?? null) === 'ai-place-photo-analysis-input/v4' && $input->photos === []
            && is_string($context->payload['session_id'] ?? null) && ($context->payload['media_id'] ?? null) === null) {
            return [];
        }
        $photo = $input->photos[0] ?? null;
        if (! $photo instanceof stdClass || ! is_string($photo->id ?? null) || ! is_string($photo->sha256 ?? null) || $this->photos === null) {
            throw new AiUnavailable();
        }
        if (($context->payload['media_id'] ?? null) !== $photo->id || ($context->payload['source_sha256'] ?? null) !== $photo->sha256) {
            throw new AiUnavailable();
        }
        $projection = $this->photos->project($context->userId, $photo->id, $photo->sha256);
        if (($context->payload['projection_sha256'] ?? null) !== $projection->sha256 || ($context->payload['projection_revision'] ?? null) !== $projection->revision) {
            throw new AiUnavailable();
        }
        return [new \App\Shared\Contracts\Ai\AiModelImage('photo_1', $projection)];
    }

    private function duration(float $started): int
    {
        return max(0, (int) round((($this->clock)() - $started) * 1000));
    }

    /** @param list<string> $zoneIds */
    private function preflight(AiTaskConfiguration $configuration, OperationContext $context, string $inputJson, array $zoneIds): stdClass
    {
        try {
            $input = $this->contracts->input($configuration, $inputJson);
        } catch (AiContractViolation) {
            throw new AiResponseRejected(AiRejectionReason::Structure);
        }
        if (! $input->facts instanceof stdClass) {
            throw new AiResponseRejected(AiRejectionReason::Structure);
        }
        $facts = new FactSnapshot($input->facts, CarbonImmutable::now('UTC'));
        $this->references->input($context, $input, $facts, $zoneIds);
        return $input;
    }
}
