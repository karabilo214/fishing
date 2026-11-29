<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

use InvalidArgumentException;

final readonly class ResearchCandidatePack
{
    /** @param list<ResearchCandidate> $candidates */
    public function __construct(public string $version, public string $registryVersion, public string $packSha256, public string $registrySha256, public array $candidates) {}

    public function candidate(string $id): ResearchCandidate
    {
        foreach ($this->candidates as $candidate) {
            if ($candidate->id === $id) {
                return $candidate;
            }
        }

        throw new InvalidArgumentException('Unknown research candidate.');
    }
}
