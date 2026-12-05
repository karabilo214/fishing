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
use JsonException;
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
        if (! in_array($configuration->outputContractVersion, ['ai-output/v2', 'ai-ranking-output/v1', 'ai-tackle-recognition-output/v1','ai-fish-recognition-output/v1','ai-place-photo-analysis-output/v1','ai-place-photo-analysis-output/v2','ai-place-photo-analysis-output/v3','ai-place-photo-analysis-output/v4','ai-place-photo-analysis-output/v5'], true)) {
            throw new AiResponseRejected(AiRejectionReason::Structure);
        }
        try {
            $input = $this->contracts->input($configuration, $inputJson);
            if ($configuration->outputContractVersion === 'ai-place-photo-analysis-output/v5') {
                $outputJson = $this->normalizePointAnswer($outputJson);
            }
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
            $tactics = $configuration->outputContractVersion === 'ai-place-photo-analysis-output/v5';
            $priorities = $tactics || in_array($configuration->outputContractVersion, ['ai-place-photo-analysis-output/v3', 'ai-place-photo-analysis-output/v4'], true);
            $casting = $configuration->outputContractVersion !== 'ai-place-photo-analysis-output/v1';
            $expectedInputs = match ($configuration->outputContractVersion) {
                'ai-place-photo-analysis-output/v3', 'ai-place-photo-analysis-output/v4', 'ai-place-photo-analysis-output/v5' => ['ai-place-photo-analysis-input/v4'],
                'ai-place-photo-analysis-output/v2' => ['ai-place-photo-analysis-input/v2', 'ai-place-photo-analysis-input/v3'],
                default => ['ai-place-photo-analysis-input/v1'],
            };
            if ($priorities && isset($input->session_reference) && $output->missing_data !== []) {
                // The validated gaps determine completeness for the live UI.
                if ($output->status === 'ok') {
                    $output->status = 'partial';
                }
                if ($output->data_quality === 'complete') {
                    $output->data_quality = 'partial';
                }
            }
            if ($configuration->task !== \App\Shared\Contracts\Ai\AiTaskType::PhotoAnalysis
                || ! in_array($configuration->inputContractVersion, $expectedInputs, true) || $output->valid_until !== null
                || ($output->status === 'unavailable' && ($output->recommendations !== [] || $output->findings !== []))
                || ($output->status === 'ok' && $output->missing_data !== [])
                || ($output->data_quality === 'complete' && $output->missing_data !== [])) {
                throw new AiResponseRejected(AiRejectionReason::Facts);
            }
            $decision = $casting ? $this->rules->decision($context, $inputJson, $now) : AiRegulationDecision::Unknown;
            if ($casting && $decision === AiRegulationDecision::Prohibited
                && ($output->selected_casting_candidate !== null || $output->recommendations !== [] || ($priorities && ($output->casting_priorities !== [] || $output->frame_priorities !== [])))) {
                throw new AiResponseRejected(AiRejectionReason::Rules);
            }
            if ($casting) {
                $candidateIds = array_map(
                    static fn(stdClass $candidate): string => ValidationValues::text($candidate->id),
                    ValidationValues::objects($input->casting_candidates),
                );
                if ($output->selected_casting_candidate !== null
                    && ($output->status === 'unavailable' || ! in_array($output->selected_casting_candidate, $candidateIds, true))) {
                    throw new AiResponseRejected(AiRejectionReason::ObjectAccess);
                }
                if ($priorities) {
                    if (isset($input->frame_water_points)) {
                        $allowed = $input->frame_water_points;
                        $output->frame_priorities = $tactics && is_array($allowed)
                            ? array_values(array_filter(
                                ValidationValues::objects($output->frame_priorities),
                                static fn(stdClass $grade): bool => in_array(
                                    self::frameCoordinates($grade),
                                    $allowed,
                                    true,
                                ),
                            ))
                            : [];
                    }
                    if ($tactics && $output->recommendations === [] && $output->status !== 'unavailable') {
                        $output->recommendations = $this->recommendationsFromPoints($output);
                    }
                    if ($input->photos === [] && ($output->findings !== [] || $output->frame_priorities !== [])) {
                        throw new AiResponseRejected(AiRejectionReason::Facts);
                    }
                    if (($output->casting_priorities !== [] || $output->frame_priorities !== []
                            || (isset($input->session_reference) && $output->status !== 'unavailable')) && $output->recommendations === []) {
                        throw new AiResponseRejected(AiRejectionReason::Facts);
                    }
                    $graded = [];
                    foreach (ValidationValues::objects($output->casting_priorities) as $grade) {
                        $id = ValidationValues::text($grade->id);
                        if ($output->status === 'unavailable' || ! in_array($id, $candidateIds, true) || isset($graded[$id])) {
                            throw new AiResponseRejected(AiRejectionReason::ObjectAccess);
                        }
                        if ($tactics) {
                            $this->pointTactics($grade, []);
                        }
                        $graded[$id] = $grade->priority;
                    }
                    if ($output->selected_casting_candidate !== null && ($graded[$output->selected_casting_candidate] ?? null) !== 'high') {
                        throw new AiResponseRejected(AiRejectionReason::Facts);
                    }
                    if ($output->frame_priorities !== []) {
                        if ($candidateIds !== [] || $output->status === 'unavailable') {
                            throw new AiResponseRejected(AiRejectionReason::Facts);
                        }
                        $observedCells = [];
                        foreach (ValidationValues::objects($output->findings) as $finding) {
                            if ($finding->kind === 'observation') {
                                $observedCells = [...$observedCells, ...ValidationValues::strings($finding->cells)];
                            }
                        }
                        $frameCells = [];
                        foreach (ValidationValues::objects($output->frame_priorities) as $grade) {
                            $cell = ValidationValues::text($grade->cell);
                            if ((! $tactics && ! in_array($cell, $observedCells, true)) || isset($frameCells[$cell])) {
                                throw new AiResponseRejected(AiRejectionReason::Facts);
                            }
                            if ($tactics) {
                                $this->framePoint($grade, ValidationValues::text($cell));
                                $this->pointTactics($grade, ValidationValues::objects($facts->sectionData('local_depth')->bands ?? []));
                            }
                            $frameCells[$cell] = true;
                        }
                    }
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

    private function normalizePointAnswer(string $json): string
    {
        if (strlen($json) > 2_000_000) {
            return $json;
        }
        try {
            $answer = json_decode($json, depth: 64, flags: JSON_THROW_ON_ERROR);
            if (! $answer instanceof stdClass) {
                return $json;
            }
            $rawFindings = $answer->findings ?? [];
            if (is_array($rawFindings)) {
                $findings = [];
                foreach ($rawFindings as $finding) {
                    if ($finding instanceof stdClass && isset($finding->kind, $finding->cells, $finding->text)) {
                        $finding->confidence ??= null;
                        $findings[] = $finding;
                    }
                }
                $answer->findings = $findings;
            }
            if (! property_exists($answer, 'recommendations')) {
                $answer->recommendations = [];
            }
            return json_encode($answer, JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            return $json;
        }
    }

    /** @return list<stdClass> */
    private function recommendationsFromPoints(stdClass $output): array
    {
        $points = [
            ...ValidationValues::objects($output->casting_priorities),
            ...ValidationValues::objects($output->frame_priorities),
        ];
        $recommendations = [];
        foreach (['high', 'medium'] as $priority) {
            foreach ($points as $point) {
                $tactics = $point->tactics ?? null;
                if ($point->priority !== $priority || ! $tactics instanceof stdClass) {
                    continue;
                }
                $details = [];
                $title = null;
                foreach (['tackle', 'retrieve', 'depths'] as $section) {
                    $card = $tactics->{$section} ?? null;
                    if (! $card instanceof stdClass) {
                        throw new AiResponseRejected(AiRejectionReason::Structure);
                    }
                    $title ??= ValidationValues::text($card->title);
                    $details[] = ValidationValues::text($card->detail);
                }
                $recommendations[] = (object) [
                    'id' => 'point-' . ValidationValues::text($point->id ?? $point->cell),
                    'title' => $title,
                    'reason' => implode(' ', $details),
                    'confidence' => null, 'source_ids' => [], 'tackle_ids' => [],
                    'zone_ids' => [], 'warnings' => [], 'fact_claim_ids' => [],
                ];
                break;
            }
        }
        return $recommendations;
    }

    /** @param list<stdClass> $bands */
    private function pointTactics(stdClass $grade, array $bands): void
    {
        $tactics = $grade->tactics ?? null;
        $depths = $tactics instanceof stdClass ? $tactics->depths : null;
        if (! $depths instanceof stdClass) {
            throw new AiResponseRejected(AiRejectionReason::Structure);
        }
        $bandStart = $depths->band_from_m ?? null;
        if ($bandStart === null) {
            return;
        }
        foreach ($bands as $band) {
            if ($band->from_m === $bandStart) {
                return;
            }
        }
        throw new AiResponseRejected(AiRejectionReason::Facts);
    }

    /** @return array{float,float} */
    private static function frameCoordinates(stdClass $grade): array
    {
        $point = $grade->point ?? null;
        $x = $point instanceof stdClass ? ($point->x ?? null) : null;
        $y = $point instanceof stdClass ? ($point->y ?? null) : null;
        if ((! is_int($x) && ! is_float($x)) || (! is_int($y) && ! is_float($y))) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        return [(float) $x, (float) $y];
    }

    private function framePoint(stdClass $grade, string $cell): void
    {
        [$x, $y] = self::frameCoordinates($grade);
        if ((int) floor($x * 3) !== ord($cell[0]) - ord('A')
            || (int) floor($y * 3) !== ord($cell[1]) - ord('1')) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
    }
}
