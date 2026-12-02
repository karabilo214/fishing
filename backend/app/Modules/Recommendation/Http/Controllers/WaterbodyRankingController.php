<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Http\Controllers;

use App\Modules\Recommendation\Application\Ranking\WaterbodyRankings;
use App\Modules\Recommendation\Http\Requests\WaterbodyRankingRequest;
use App\Shared\Infrastructure\Operations\Operation;
use App\Shared\Infrastructure\Operations\OperationResource;
use App\Shared\Security\ActorKey;
use Dedoc\Scramble\Attributes\HeaderParameter;
use Dedoc\Scramble\Attributes\Response as DocumentedResponse;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Http\JsonResponse;

final readonly class WaterbodyRankingController
{
    public function __construct(private WaterbodyRankings $recommendations) {}

    /** Current waterbody ranking from verified cache. Null means no reusable answer; never starts AI. */
    #[DocumentedResponse(200, type: 'array{data: array{sources: list<array<string, mixed>>, ranking: list<array<string, mixed>>, excluded: list<array<string, mixed>>, fact_claims: list<array<string, mixed>>, status: string, data_quality: string, missing_data: list<string>, valid_until: string|null, task_version: string, cached: bool, checked_at: string, warnings: list<string>}|null}')]
    #[HeaderParameter('X-Account-Scope', description: 'Optional SHA-256 of the expected account UUID. A mismatch is rejected before processing.', required: false, type: 'string')]
    public function index(WaterbodyRankingRequest $request): JsonResponse
    {
        return response()->json(['data' => $this->recommendations->read($this->owner($request), $request->scope())]);
    }

    /** Generate a waterbody ranking asynchronously, or return a free verified cache hit (200).
     * A queued operation returns 202 with Location; poll GET /operations/{id} for its checked result.
     */
    #[DocumentedResponse(200, type: 'array{data: array{sources: list<array<string, mixed>>, ranking: list<array<string, mixed>>, excluded: list<array<string, mixed>>, fact_claims: list<array<string, mixed>>, status: string, data_quality: string, missing_data: list<string>, valid_until: string|null, task_version: string, cached: bool, checked_at: string, warnings: list<string>, quota_units: int}}')]
    #[HeaderParameter('Idempotency-Key', description: 'Stable key for this user operation; 8–255 ASCII letters, digits or . _ : -.', required: true, type: 'string')]
    #[HeaderParameter('X-Account-Scope', description: 'Optional SHA-256 of the expected account UUID. A mismatch is rejected before processing.', required: false, type: 'string')]
    public function generate(WaterbodyRankingRequest $request): JsonResponse
    {
        $result = $this->recommendations->generate($this->owner($request), $request->scope(), $request->header('Idempotency-Key', ''));
        return $result instanceof Operation ? OperationResource::accepted($result) : response()->json(['data' => [...$result, 'quota_units' => 0]]);
    }

    private function owner(WaterbodyRankingRequest $request): string
    {
        $user = $request->user();
        if (! $user instanceof Authenticatable) {
            throw new AuthenticationException();
        }
        return ActorKey::identifier($user);
    }
}
