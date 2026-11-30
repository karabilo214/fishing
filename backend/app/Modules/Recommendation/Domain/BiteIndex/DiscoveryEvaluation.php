<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

/**
 * Rate multiplier of one confirmed discovery function, relative to its reference value.
 * Not a bite-index value: mapping to the 0–100 scale is decided elsewhere.
 */
final readonly class DiscoveryEvaluation
{
    /**
     * @param list<string> $missingFields
     * @param list<string> $outOfDomainFields
     */
    public function __construct(
        public string $functionId,
        public DiscoveryStatus $status,
        public ?float $multiplier,
        public ?NumericInterval $interval,
        public array $missingFields,
        public array $outOfDomainFields,
    ) {}

    /**
     * @return array{function_id: string, status: string, rate_multiplier: ?float,
     * rate_multiplier_interval: ?array{float, float}, index: null, missing_fields: list<string>,
     * out_of_domain_fields: list<string>}
     */
    public function toArray(): array
    {
        return [
            'function_id' => $this->functionId,
            'status' => $this->status->value,
            'rate_multiplier' => $this->multiplier,
            'rate_multiplier_interval' => $this->interval?->toArray(),
            'index' => null,
            'missing_fields' => $this->missingFields,
            'out_of_domain_fields' => $this->outOfDomainFields,
        ];
    }
}
