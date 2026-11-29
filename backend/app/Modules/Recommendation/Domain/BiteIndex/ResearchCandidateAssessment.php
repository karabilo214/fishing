<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

final readonly class ResearchCandidateAssessment
{
    /** @param list<EvidenceReference> $sources */
    public function __construct(
        public string $candidateId,
        public ConditionResult $conditions,
        public ?NumericInterval $delta,
        public ?NumericInterval $preview,
        public float $assumedGain,
        public ?float $assumedBaseline,
        public array $sources,
    ) {}

    public function status(): string
    {
        return $this->conditions->status === ConditionStatus::Matched ? 'applicable_in_sandbox' : $this->conditions->status->value;
    }

    /**
     * @return array{candidate_id: string, status: string, index: null, eligible_for_index: false,
     * delta_interval: ?array{float, float}, preview_interval: ?array{float, float},
     * assumed_gain: float, assumed_baseline: ?float, missing_fields: list<string>,
     * mismatched_fields: list<string>, source_refs: list<array{artifact: string, report_sha256: string, dataset_doi: ?string}>}
     */
    public function toArray(): array
    {
        return [
            'candidate_id' => $this->candidateId,
            'status' => $this->status(),
            'index' => null,
            'eligible_for_index' => false,
            'delta_interval' => $this->delta?->toArray(),
            'preview_interval' => $this->preview?->toArray(),
            'assumed_gain' => $this->assumedGain,
            'assumed_baseline' => $this->assumedBaseline,
            'missing_fields' => $this->conditions->missingFields,
            'mismatched_fields' => $this->conditions->mismatchedFields,
            'source_refs' => array_map(static fn(EvidenceReference $source): array => $source->toArray(), $this->sources),
        ];
    }
}
