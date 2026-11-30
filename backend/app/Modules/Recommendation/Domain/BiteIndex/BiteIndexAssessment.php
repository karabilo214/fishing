<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

/**
 * Bite activity index for one species and one set of facts (ADR-0013).
 * The index means activity relative to typical conditions, never a catch probability.
 * Completeness is reported separately from the value (ADR-0007, decision of 29.11.2026).
 */
final readonly class BiteIndexAssessment
{
    /** @param list<BiteIndexContribution> $contributions */
    public function __construct(
        public BiteIndexStatus $status,
        public ?float $index,
        public ?NumericInterval $indexInterval,
        public ?float $rateRatio,
        public ?float $completeness,
        public array $contributions,
        public ?string $packageVersion,
        public ?string $packageSha256,
    ) {}

    public static function withoutPackage(): self
    {
        return new self(BiteIndexStatus::NoPackage, null, null, null, null, [], null, null);
    }

    /**
     * @return array{status: string, index: ?float, index_interval: ?array{float, float}, rate_ratio: ?float,
     * completeness: ?float, meaning: string, scale: array{formula: string, minimum: float, maximum: float, typical: float},
     * contributions: list<array{function_id: string, status: string, rate_ratio: ?float, missing_fields: list<string>, out_of_domain_fields: list<string>}>,
     * package: ?array{version: string, sha256: string}}
     */
    public function toArray(): array
    {
        return [
            'status' => $this->status->value,
            'index' => $this->index,
            'index_interval' => $this->indexInterval?->toArray(),
            'rate_ratio' => $this->rateRatio,
            'completeness' => $this->completeness,
            'meaning' => 'activity_relative_to_typical_conditions',
            'scale' => ['formula' => '100*r/(1+r), r = mu/mu_typ', 'minimum' => ActivityIndexScale::MINIMUM, 'maximum' => ActivityIndexScale::MAXIMUM, 'typical' => ActivityIndexScale::TYPICAL],
            'contributions' => array_map(static fn(BiteIndexContribution $c): array => $c->toArray(), $this->contributions),
            'package' => $this->packageVersion === null || $this->packageSha256 === null ? null : ['version' => $this->packageVersion, 'sha256' => $this->packageSha256],
        ];
    }
}
