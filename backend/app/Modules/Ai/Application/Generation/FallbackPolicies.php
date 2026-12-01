<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Generation;

use App\Modules\Ai\Domain\Generation\FallbackPolicy;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use Illuminate\Contracts\Config\Repository;
use InvalidArgumentException;

final readonly class FallbackPolicies
{
    public function __construct(private Repository $config) {}

    public function for(AiTaskType $task): FallbackPolicy
    {
        $routes = $this->config->get('ai.routes');
        $route = is_array($routes) ? ($routes[$task->value] ?? null) : null;
        if (! is_array($route)) {
            throw new AiUnavailable();
        }
        $keys = array_keys($route);
        sort($keys);
        if ($keys !== ['attempt_timeout_seconds', 'fallback_version', 'primary_version', 'total_timeout_seconds']
            || ! is_string($route['primary_version']) || (! is_string($route['fallback_version']) && $route['fallback_version'] !== null)
            || ! is_int($route['attempt_timeout_seconds']) || ! is_int($route['total_timeout_seconds'])) {
            throw new AiUnavailable();
        }
        try {
            return new FallbackPolicy($route['primary_version'], $route['fallback_version'], $route['attempt_timeout_seconds'], $route['total_timeout_seconds']);
        } catch (InvalidArgumentException) {
            throw new AiUnavailable();
        }
    }
}
