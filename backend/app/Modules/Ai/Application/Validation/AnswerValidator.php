<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Validation;

use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiContractViolation;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiRegulationDecision;
use App\Shared\Contracts\Ai\AiRegulationVerifier;
use App\Shared\Contracts\Ai\AiRejectionReason;
use App\Shared\Contracts\Ai\AiResponseRejected;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\CheckedAiAnswer;
use App\Shared\Contracts\Operations\OperationContext;
use Carbon\CarbonImmutable;
use stdClass;

final readonly class AnswerValidator implements AiAnswerValidation
{
    public function __construct(private AiJsonContracts $contracts, private ReferenceChecks $references, private FactClaims $claims, private AiRegulationVerifier $rules) {}

    public function validate(AiTaskConfiguration $configuration, OperationContext $context, string $inputJson, string $outputJson, array $zoneIds = []): CheckedAiAnswer
    {
        if ($configuration->outputContractVersion !== 'ai-output/v2') {
            throw new AiResponseRejected(AiRejectionReason::Structure);
        }
        try {
            $input = $this->contracts->input($configuration, $inputJson);
            $output = $this->contracts->output($configuration, $outputJson);
        } catch (AiContractViolation) {
            throw new AiResponseRejected(AiRejectionReason::Structure);
        }
        if (! $input->facts instanceof stdClass) {
            throw new AiResponseRejected(AiRejectionReason::Structure);
        }
        $now = CarbonImmutable::now('UTC');
        $facts = new FactSnapshot($input->facts, $now);
        $this->references->check($context, $input, $output, $facts, $now, $zoneIds);
        $decision = $this->rules->decision($context, $inputJson, $now);
        $this->claims->check($output, $facts, $now, $decision);
        $recommendations = ValidationValues::objects($output->recommendations);
        $missing = ValidationValues::strings($output->missing_data);
        if (($output->status === 'unavailable' && $recommendations !== [])
            || ($output->status === 'ok' && $missing !== [])
            || ($output->data_quality === 'complete' && $missing !== [])) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        if ($decision === AiRegulationDecision::Prohibited && $recommendations !== []) {
            throw new AiResponseRejected(AiRejectionReason::Rules);
        }
        $warnings = ['ai_interpretation_not_guaranteed'];
        if ($decision === AiRegulationDecision::Unknown) {
            $warnings[] = 'legality_unconfirmed';
        }
        if ($output->valid_until === null) {
            $warnings[] = 'validity_unknown';
        }
        return new CheckedAiAnswer(json_encode($output, JSON_THROW_ON_ERROR), $decision, $warnings, $now->format(DATE_ATOM), hash('sha256', $inputJson));
    }
}
