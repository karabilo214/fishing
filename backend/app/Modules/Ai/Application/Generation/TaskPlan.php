<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Generation;

use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiTaskPlan;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;

final readonly class TaskPlan implements AiTaskPlan
{
    public function __construct(private FallbackPolicies $policies, private AiTaskRegistry $registry) {}

    public function configurations(AiTaskType $task): array
    {
        $policy = $this->policies->for($task);
        try {
            $result = [$this->registry->resolve($task, $policy->primaryVersion)];
            if ($policy->fallbackVersion !== null) {
                $result[] = $this->registry->resolve($task, $policy->fallbackVersion);
            }
            return $result;
        } catch (AiConfigurationUnavailable) {
            throw new AiUnavailable();
        }
    }
}
