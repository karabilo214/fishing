<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

/** Contribution of one confirmed function to the activity index: why the index moved. */
final readonly class BiteIndexContribution
{
    /**
     * @param list<string> $missingFields
     * @param list<string> $outOfDomainFields
     */
    public function __construct(
        public string $functionId,
        public DiscoveryStatus $status,
        public ?float $rateRatio,
        public array $missingFields,
        public array $outOfDomainFields,
    ) {}

    /** @return array{function_id: string, status: string, rate_ratio: ?float, missing_fields: list<string>, out_of_domain_fields: list<string>} */
    public function toArray(): array
    {
        return [
            'function_id' => $this->functionId,
            'status' => $this->status->value,
            'rate_ratio' => $this->rateRatio,
            'missing_fields' => $this->missingFields,
            'out_of_domain_fields' => $this->outOfDomainFields,
        ];
    }
}
