<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

use InvalidArgumentException;

final readonly class ResearchCandidate
{
    /**
     * @param list<Condition> $conditions
     * @param list<EvidenceReference> $sources
     */
    public function __construct(public string $id, public array $conditions, public ResearchSignal $signal, public array $sources)
    {
        if ($conditions === [] || $sources === []) {
            throw new InvalidArgumentException('Research candidate needs conditions and evidence.');
        }

        if (preg_match('/^[a-z0-9][a-z0-9_-]*$/D', $id) !== 1) {
            throw new InvalidArgumentException('Invalid research candidate identity.');
        }
    }
}
