<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Generation;

use App\Modules\Ai\Application\Validation\FactSnapshot;
use App\Modules\Ai\Application\Validation\ReferenceChecks;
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
use stdClass;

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
        ?Closure $clock = null,
    ) {
        $this->clock = $clock ?? static fn(): float => (float) hrtime(true) / 1e9;
    }

    public function generate(AiTaskType $task, OperationContext $context, string $inputJson, array $zoneIds = []): AiGenerationResult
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
        if ($primary->outputContractVersion !== 'ai-output/v2') {
            throw new AiUnavailable();
        }
        $deadline = $started + $policy->totalTimeoutSeconds;
        $calls = 0;
        foreach ($candidates as $index => $configuration) {
            $input = $this->preflight($configuration, $context, $inputJson, $zoneIds);
            $remaining = $deadline - ($this->clock)();
            if ($remaining <= 0) {
                throw new AiUnavailable();
            }
            $adapter = $this->adapters->for($configuration->provider);
            if ($adapter === null || ($input->photos !== [] && ! $configuration->acceptsImages)) {
                continue;
            }
            $call = new AiModelCall(
                $configuration,
                $inputJson,
                $this->contracts->schema($task, AiContractDirection::Output, $configuration->outputContractVersion),
                min((float) $policy->attemptTimeoutSeconds, $remaining),
                hash('sha256', $context->operationId . ':' . $configuration->version . ':' . $configuration->modelKey . ':' . hash('sha256', $inputJson)),
            );
            $calls++;
            $callStarted = ($this->clock)();
            try {
                $reply = $adapter->generate($call);
            } catch (AiCallFailure) {
                continue;
            }
            if (($this->clock)() >= $deadline) {
                throw new AiUnavailable();
            }
            if ($reply->status === AiModelReplyStatus::Refused) {
                throw new AiModelRefused();
            }
            if (($this->clock)() - $callStarted >= $call->timeoutSeconds || $reply->status === AiModelReplyStatus::Truncated) {
                continue;
            }
            try {
                $checked = $this->validation->validate($configuration, $context, $inputJson, $reply->json, $zoneIds);
            } catch (AiResponseRejected $error) {
                if (! in_array($error->reason, [AiRejectionReason::Structure, AiRejectionReason::Facts, AiRejectionReason::Source], true)) {
                    throw $error;
                }
                continue;
            }
            if (($this->clock)() >= $deadline) {
                throw new AiUnavailable();
            }
            return new AiGenerationResult($checked, $configuration->version, $configuration->modelKey, $index > 0, $calls);
        }
        throw new AiUnavailable();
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
