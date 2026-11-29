<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

use InvalidArgumentException;

final readonly class EvidenceReference
{
    public function __construct(public string $artifact, public string $reportSha256, public ?string $datasetDoi = null)
    {
        if (preg_match('/^[a-zA-Z0-9_-]+\.json$/D', $artifact) !== 1 || preg_match('/^[a-f0-9]{64}$/D', $reportSha256) !== 1) {
            throw new InvalidArgumentException('Invalid research evidence reference.');
        }
    }

    /** @return array{artifact: string, report_sha256: string, dataset_doi: ?string} */
    public function toArray(): array
    {
        return ['artifact' => $this->artifact, 'report_sha256' => $this->reportSha256, 'dataset_doi' => $this->datasetDoi];
    }
}
