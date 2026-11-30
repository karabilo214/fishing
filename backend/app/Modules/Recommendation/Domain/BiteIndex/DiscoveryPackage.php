<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

use InvalidArgumentException;

final readonly class DiscoveryPackage
{
    /** @param list<DiscoveryFunction> $functions */
    public function __construct(
        public string $version,
        public string $packageSha256,
        public string $runId,
        public string $resultSha256,
        public string $policyVersion,
        public array $functions,
        public int $experimentalEntries,
    ) {}

    public function function(string $id): DiscoveryFunction
    {
        foreach ($this->functions as $function) {
            if ($function->id === $id) {
                return $function;
            }
        }

        throw new InvalidArgumentException('Unknown discovery function.');
    }
}
