<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Ranking;

use App\Modules\Ai\Application\Validation\FactClaims;
use App\Modules\Ai\Application\Validation\FactSnapshot;
use App\Modules\Ai\Application\Validation\ReferenceChecks;
use App\Modules\Ai\Application\Validation\ValidationValues;
use App\Shared\Contracts\Ai\AiRegulationDecision;
use App\Shared\Contracts\Ai\AiRegulationVerifier;
use App\Shared\Contracts\Ai\AiRejectionReason;
use App\Shared\Contracts\Ai\AiResponseRejected;
use App\Shared\Contracts\Ai\CheckedAiAnswer;
use App\Shared\Contracts\Operations\OperationContext;
use DateTimeImmutable;
use stdClass;

/** Order and reasons remain model interpretation; membership and factual scopes are checked. */
final readonly class RankingAnswerValidator
{
    public function __construct(private ReferenceChecks $references, private FactClaims $claims, private AiRegulationVerifier $rules) {}

    public function validate(OperationContext $context, stdClass $input, stdClass $output, string $inputJson, DateTimeImmutable $now): CheckedAiAnswer
    {
        $ranking = new RankingInput($input, $now);
        if (! $input->facts instanceof stdClass) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        $facts = new FactSnapshot($input->facts, $now);
        $this->references->check($context, $input, $output, $facts, $now);
        $this->validity($input, $output, $ranking);
        $decisions = [];
        $claimScopes = [];
        foreach ($ranking->candidates as $key => $candidate) {
            $decisions[$key] = $this->rules->decision($context, $candidate['input_json'], $now);
        }
        foreach (ValidationValues::objects($output->fact_claims) as $claim) {
            $section = ValidationValues::text($claim->section);
            $key = $this->scope($section, $ranking);
            if ($section === $key . '_regulations' && $decisions[$key] === AiRegulationDecision::Unknown) {
                throw new AiResponseRejected(AiRejectionReason::Rules);
            }
            $claimScopes[ValidationValues::text($claim->id)] = $key;
        }
        $seen = [];
        foreach (ValidationValues::objects($output->recommendations) as $recommendation) {
            $key = ValidationValues::text($recommendation->id);
            if (! isset($ranking->candidates[$key]) || in_array($key, $seen, true)) {
                throw new AiResponseRejected(AiRejectionReason::ObjectAccess);
            }
            if ($decisions[$key] === AiRegulationDecision::Prohibited) {
                throw new AiResponseRejected(AiRejectionReason::Rules);
            }
            $candidate = new FactSnapshot($ranking->candidates[$key]['facts'], $now);
            $candidate->sectionsForSources(ValidationValues::strings($recommendation->source_ids));
            foreach (ValidationValues::strings($recommendation->fact_claim_ids) as $id) {
                if (($claimScopes[$id] ?? null) !== $key) {
                    throw new AiResponseRejected(AiRejectionReason::Facts);
                }
            }
            $seen[] = $key;
        }
        foreach (ValidationValues::objects($output->excluded) as $excluded) {
            $key = ValidationValues::text($excluded->id);
            if (! isset($ranking->candidates[$key]) || in_array($key, $seen, true)) {
                throw new AiResponseRejected(AiRejectionReason::ObjectAccess);
            }
            $seen[] = $key;
        }
        if (($output->recommendations === [] && $output->status !== 'unavailable')
            || array_diff(array_keys($ranking->candidates), $seen) !== [] || ($output->status === 'unavailable' && $output->recommendations !== [])
            || ($output->status === 'ok' && $output->missing_data !== []) || ($output->data_quality === 'complete' && $output->missing_data !== [])) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        $this->claims->check($output, $facts, $now, AiRegulationDecision::Allowed);
        $warnings = ['ai_interpretation_not_guaranteed'];
        if (in_array(AiRegulationDecision::Unknown, $decisions, true)) {
            $warnings[] = 'legality_unconfirmed';
        }
        if (in_array(AiRegulationDecision::Prohibited, $decisions, true)) {
            $warnings[] = 'some_candidates_prohibited';
        }
        if ($output->valid_until === null) {
            $warnings[] = 'validity_unknown';
        }
        $unique = array_unique(array_map(static fn(AiRegulationDecision $decision): string => $decision->value, $decisions));
        $aggregate = count($unique) === 1 ? AiRegulationDecision::from(array_values($unique)[0]) : AiRegulationDecision::Unknown;
        return new CheckedAiAnswer(json_encode($output, JSON_THROW_ON_ERROR), $aggregate, $warnings, $now->format(DATE_ATOM), hash('sha256', $inputJson), $decisions);
    }

    private function validity(stdClass $input, stdClass $output, RankingInput $ranking): void
    {
        if ($output->valid_until === null) {
            return;
        }
        $until = FactSnapshot::instant($output->valid_until);
        if (! $input->facts instanceof stdClass || ! $input->facts->period instanceof stdClass
            || $until > FactSnapshot::instant($input->facts->period->end_exclusive)) {
            throw new AiResponseRejected(AiRejectionReason::Freshness);
        }
        foreach ($ranking->candidates as $candidate) {
            $sections = $candidate['facts']->sections;
            $weather = $sections instanceof stdClass ? ($sections->weather ?? null) : null;
            if (! $weather instanceof stdClass || ! is_array($weather->sources)) {
                throw new AiResponseRejected(AiRejectionReason::Freshness);
            }
            foreach ([$weather, ...$weather->sources] as $source) {
                if (! $source instanceof stdClass || ! is_string($source->expires_at ?? null)
                    || $until > FactSnapshot::instant($source->expires_at)) {
                    throw new AiResponseRejected(AiRejectionReason::Freshness);
                }
            }
        }
    }

    private function scope(string $section, RankingInput $input): string
    {
        foreach (array_keys($input->candidates) as $key) {
            if (str_starts_with($section, $key . '_')) {
                return $key;
            }
        }
        throw new AiResponseRejected(AiRejectionReason::Facts);
    }
}
