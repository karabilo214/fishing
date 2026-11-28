<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Bootstrap;

use App\Shared\Contracts\Bootstrap\BootstrapSection;
use Laravel\Pennant\FeatureManager;

/**
 * Feature flags resolved for the user (spec §35: controlled rollout).
 * Convention: features are defined with the user UUID (string) as scope.
 */
final readonly class FeatureFlagsSection implements BootstrapSection
{
    public function __construct(private FeatureManager $features) {}

    public function key(): string
    {
        return 'features';
    }

    public function data(string $userId): array
    {
        /** @var array<string, mixed> $values */
        $values = $this->features->for($userId)->all();

        return $values;
    }
}
