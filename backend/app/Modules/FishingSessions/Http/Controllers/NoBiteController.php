<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Http\Controllers;

use App\Modules\FishingSessions\Application\NoBite\NoBiteRequests;
use App\Modules\FishingSessions\Http\Requests\NoBiteRequest;
use App\Shared\Infrastructure\Operations\OperationResource;
use App\Shared\Security\ActorKey;
use Dedoc\Scramble\Attributes\HeaderParameter;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Http\JsonResponse;
use LogicException;

final readonly class NoBiteController
{
    public function __construct(private NoBiteRequests $analysis) {}

    #[HeaderParameter('Idempotency-Key', description: 'Stable explicit paid analysis intent; reuse to reconcile uncertain delivery.', required: true, type: 'string')]
    #[HeaderParameter('X-Account-Scope', description: 'SHA-256 of the expected account UUID.', required: false, type: 'string')]
    public function __invoke(NoBiteRequest $request, string $session): JsonResponse
    {
        $user = $request->user();
        if (!$user instanceof Authenticatable) {
            throw new AuthenticationException();
        }
        $language = $request->validated('language');
        if (!is_string($language)) {
            throw new LogicException('Invalid analysis language.');
        }
        /** @var array<string,mixed> $scope */
        $scope = $request->validated('context', []);
        return OperationResource::accepted($this->analysis->start(ActorKey::identifier($user), $session, $language, $request->header('Idempotency-Key', ''), $scope));
    }
}
