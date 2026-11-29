<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Bootstrap;

use App\Shared\Contracts\Bootstrap\BootstrapSection;
use App\Shared\Security\ActorKey;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Contracts\Container\Container;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

final readonly class BootstrapController
{
    public function __construct(private Container $container) {}

    /**
     * Everything the app needs after start in one request (spec §5): account, profile,
     * feature flags, server time. Later phases add subscription, quota and recommendations.
     *
     * @response array{data: array<string, mixed>}
     */
    public function __invoke(Request $request): JsonResponse
    {
        $user = $request->user();

        if (! $user instanceof Authenticatable) {
            throw new AuthenticationException();
        }

        $userId = ActorKey::identifier($user);
        $data = [];

        /** @var iterable<BootstrapSection> $sections */
        $sections = $this->container->tagged(BootstrapSection::TAG);

        foreach ($sections as $section) {
            $data[$section->key()] = $section->data($userId);
        }

        return new JsonResponse(['data' => $data]);
    }
}
