<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Application;

use App\Modules\Recommendation\Domain\BiteIndex\BiteIndexAssessment;
use App\Modules\Recommendation\Domain\BiteIndex\BiteIndexCalculator;
use App\Modules\Recommendation\Domain\BiteIndex\DiscoveryPackage;
use App\Modules\Recommendation\Infrastructure\BiteIndex\DiscoveryPackageLoader;
use Illuminate\Contracts\Config\Repository;
use RuntimeException;

/**
 * Bite activity index with the operator-pinned discovery package.
 *
 * The package is loaded once per process. A configured but unreadable or mismatching package
 * is an operational error and fails loudly; an unconfigured one yields `no_package`.
 */
final class BiteIndexService
{
    private ?DiscoveryPackage $package = null;

    public function __construct(
        private readonly Repository $config,
        private readonly DiscoveryPackageLoader $loader,
        private readonly BiteIndexCalculator $calculator,
    ) {}

    /** @param array<string, mixed> $facts */
    public function assess(string $scientificName, array $facts): BiteIndexAssessment
    {
        $package = $this->package();

        return $package === null ? BiteIndexAssessment::withoutPackage() : $this->calculator->assess($package, $scientificName, $facts);
    }

    public function package(): ?DiscoveryPackage
    {
        if ($this->package !== null) {
            return $this->package;
        }
        $path = $this->config->get('recommendation.discovery_package.path');
        $pin = $this->config->get('recommendation.discovery_package.sha256');
        if (($path === null || $path === '') && ($pin === null || $pin === '')) {
            return null;
        }
        if (! is_string($path) || ! is_string($pin) || $path === '' || $pin === '') {
            throw new RuntimeException('Bite index package requires both a path and a SHA-256 pin.');
        }
        if (str_contains($path, '://') || ! is_file($path) || ! is_readable($path)) {
            throw new RuntimeException('Configured bite index package is not a readable local file.');
        }
        $json = file_get_contents($path, false, null, 0, 1048577);
        if ($json === false) {
            throw new RuntimeException('Configured bite index package could not be read.');
        }

        return $this->package = $this->loader->load($json, $pin);
    }
}
