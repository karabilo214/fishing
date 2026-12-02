<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Http\Controllers;

use App\Modules\Recommendation\Application\DailyRecommendations;
use App\Modules\Recommendation\Http\Requests\DailyRecommendationRequest;
use App\Shared\Infrastructure\Operations\Operation;
use App\Shared\Infrastructure\Operations\OperationResource;
use App\Shared\Security\ActorKey;
use Dedoc\Scramble\Attributes\HeaderParameter;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Http\JsonResponse;

final readonly class RecommendationController
{
    public function __construct(private DailyRecommendations $recommendations) {}

    /** Current daily recommendation from verified cache. Null means no reusable answer; never starts AI. */
    #[HeaderParameter('X-Account-Scope', description: 'Optional SHA-256 of the expected account UUID. A mismatch is rejected before processing.', required: false, type: 'string')]
    public function index(DailyRecommendationRequest $request): JsonResponse
    {
        return response()->json(['data' => $this->recommendations->read($this->owner($request), $request->scope())]);
    }

    /** Generate a daily recommendation asynchronously, or return a free verified cache hit (200).
     * A queued operation returns 202 with Location; poll GET /operations/{id} for its checked result.
     */
    #[HeaderParameter('Idempotency-Key', description: 'Stable key for this user operation; 8–255 ASCII letters, digits or . _ : -.', required: true, type: 'string')]
    #[HeaderParameter('X-Account-Scope', description: 'Optional SHA-256 of the expected account UUID. A mismatch is rejected before processing.', required: false, type: 'string')]
    public function generate(DailyRecommendationRequest $request): JsonResponse
    {
        $result = $this->recommendations->generate($this->owner($request), $request->scope(), $request->header('Idempotency-Key', ''));
        return $result instanceof Operation ? OperationResource::accepted($result) : response()->json(['data' => [...$result, 'quota_units' => 0]]);
    }

    private function owner(DailyRecommendationRequest $request): string
    {
        $user = $request->user();
        if (! $user instanceof Authenticatable) {
            throw new AuthenticationException();
        }
        return ActorKey::identifier($user);
    }
}
