<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

final readonly class ConditionResult
{
    /**
     * @param list<string> $missingFields
     * @param list<string> $mismatchedFields
     */
    public function __construct(
        public ConditionStatus $status,
        public array $missingFields,
        public array $mismatchedFields,
    ) {}

    /** @return array{status: string, missing_fields: list<string>, mismatched_fields: list<string>} */
    public function toArray(): array
    {
        return [
            'status' => $this->status->value,
            'missing_fields' => $this->missingFields,
            'mismatched_fields' => $this->mismatchedFields,
        ];
    }
}
