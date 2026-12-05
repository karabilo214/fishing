<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Validation;

use App\Modules\Ai\Application\Ranking\RankingAnswerValidator;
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
use SensitiveParameter;
use stdClass;

final readonly class AnswerValidator implements AiAnswerValidation
{
    public function __construct(private AiJsonContracts $contracts, private ReferenceChecks $references, private FactClaims $claims, private AiRegulationVerifier $rules) {}

    public function validate(AiTaskConfiguration $configuration, OperationContext $context, #[SensitiveParameter] string $inputJson, #[SensitiveParameter] string $outputJson, array $zoneIds = []): CheckedAiAnswer
    {
        if (($configuration->inputContractVersion === 'ai-ranking-input/v1') !== ($configuration->outputContractVersion === 'ai-ranking-output/v1')) {
            throw new AiResponseRejected(AiRejectionReason::Structure);
        }
        if (! in_array($configuration->outputContractVersion, ['ai-output/v2', 'ai-ranking-output/v1', 'ai-tackle-recognition-output/v1','ai-fish-recognition-output/v1','ai-place-photo-analysis-output/v1','ai-place-photo-analysis-output/v2'], true)) {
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
        if ($configuration->outputContractVersion === 'ai-ranking-output/v1') {
            if ($configuration->inputContractVersion !== 'ai-ranking-input/v1') {
                throw new AiResponseRejected(AiRejectionReason::Structure);
            }
            return (new RankingAnswerValidator($this->references, $this->claims, $this->rules))->validate($context, $input, $output, $inputJson, $now);
        }
        $facts = new FactSnapshot($input->facts, $now);
        $this->references->check($context, $input, $output, $facts, $now, $zoneIds);
        if (str_starts_with($configuration->outputContractVersion, 'ai-place-photo-analysis-output/')) {
            $casting = $configuration->outputContractVersion === 'ai-place-photo-analysis-output/v2';
            $expectedInputs = $casting
                ? ['ai-place-photo-analysis-input/v2', 'ai-place-photo-analysis-input/v3']
                : ['ai-place-photo-analysis-input/v1'];
            if ($configuration->task !== \App\Shared\Contracts\Ai\AiTaskType::PhotoAnalysis
                || ! in_array($configuration->inputContractVersion, $expectedInputs, true) || $output->valid_until !== null
                || ($output->status === 'unavailable' && ($output->recommendations !== [] || $output->findings !== []))
                || ($output->status === 'ok' && $output->missing_data !== [])
                || ($output->data_quality === 'complete' && $output->missing_data !== [])) {
                throw new AiResponseRejected(AiRejectionReason::Facts);
            }
            $decision = $casting ? $this->rules->decision($context, $inputJson, $now) : AiRegulationDecision::Unknown;
            if ($casting && $decision === AiRegulationDecision::Prohibited
                && ($output->selected_casting_candidate !== null || $output->recommendations !== [])) {
                throw new AiResponseRejected(AiRejectionReason::Rules);
            }
            if ($casting && $output->selected_casting_candidate !== null) {
                $candidateIds = array_map(
                    static fn(stdClass $candidate): string => ValidationValues::text($candidate->id),
                    ValidationValues::objects($input->casting_candidates),
                );
                if ($output->status === 'unavailable'
                    || ! in_array($output->selected_casting_candidate, $candidateIds, true)) {
                    throw new AiResponseRejected(AiRejectionReason::ObjectAccess);
                }
            }
            $this->claims->check($output, $facts, $now, $decision);
            return new CheckedAiAnswer(
                json_encode($output, JSON_THROW_ON_ERROR),
                $decision,
                ['ai_interpretation_not_guaranteed', 'photo_grid_not_geographic', 'depths_not_inferred_from_photo', 'legality_unconfirmed'],
                $now->format(DATE_ATOM),
                hash('sha256', $inputJson),
            );
        }
        if ($configuration->outputContractVersion === 'ai-fish-recognition-output/v1') {
            if ($configuration->task !== \App\Shared\Contracts\Ai\AiTaskType::FishRecognition || $configuration->inputContractVersion !== 'ai-fish-recognition-input/v1' || $output->valid_until !== null
                || ($output->status === 'unavailable' && ($output->identification !== null || $output->alternatives !== [] || $output->length !== null || $output->weight !== null || $output->recommendations !== []))
                || ($output->status === 'ok' && $output->missing_data !== []) || ($output->data_quality === 'complete' && $output->missing_data !== [])) {
                throw new AiResponseRejected(AiRejectionReason::Facts);
            }
            foreach (['length' => 'm','weight' => 'kg'] as $field => $unit) {
                $range = $output->{$field};
                if ($range === null) {
                    continue;
                }
                if (!$range instanceof stdClass) {
                    throw new AiResponseRejected(AiRejectionReason::Structure);
                }
                $lower = $range->{'lower_' . $unit};
                $upper = $range->{'upper_' . $unit};
                if ((!is_float($lower) && !is_int($lower)) || (!is_float($upper) && !is_int($upper)) || !is_finite((float) $lower) || !is_finite((float) $upper) || $lower < 0 || $upper <= $lower) {
                    throw new AiResponseRejected(AiRejectionReason::Facts);
                }
            }
            return new CheckedAiAnswer(json_encode($output, JSON_THROW_ON_ERROR), AiRegulationDecision::Unknown, ['ai_interpretation_not_guaranteed','recognition_requires_confirmation','fish_measurements_unverified','legality_unconfirmed'], $now->format(DATE_ATOM), hash('sha256', $inputJson));
        }
        if ($configuration->outputContractVersion === 'ai-tackle-recognition-output/v1') {
            if ($configuration->task !== \App\Shared\Contracts\Ai\AiTaskType::TackleRecognition || $configuration->inputContractVersion !== 'ai-tackle-recognition-input/v1'
                || $output->valid_until !== null || ($output->status === 'unavailable' && ($output->proposed_fields !== null || $output->recommendations !== []))
                || ($output->status !== 'unavailable' && ! $output->proposed_fields instanceof stdClass)
                || ($output->status === 'ok' && $output->missing_data !== []) || ($output->data_quality === 'complete' && $output->missing_data !== [])) {
                throw new AiResponseRejected(AiRejectionReason::Facts);
            }
            return new CheckedAiAnswer(json_encode($output, JSON_THROW_ON_ERROR), AiRegulationDecision::Unknown, ['ai_interpretation_not_guaranteed', 'recognition_requires_confirmation', 'recognition_measurements_unverified'], $now->format(DATE_ATOM), hash('sha256', $inputJson));
        }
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
