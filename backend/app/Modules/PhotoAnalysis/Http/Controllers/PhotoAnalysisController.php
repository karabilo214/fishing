<?php

declare(strict_types=1);

namespace App\Modules\PhotoAnalysis\Http\Controllers;

use App\Modules\PhotoAnalysis\Application\PhotoAnalysisRequests;
use App\Modules\PhotoAnalysis\Http\Requests\AnalyzePlacePhotoRequest;
use App\Shared\Infrastructure\Operations\OperationResource;
use App\Shared\Security\ActorKey;
use Dedoc\Scramble\Attributes\HeaderParameter;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Http\JsonResponse;

/** @phpstan-import-type CastingInput from PhotoAnalysisRequests */
final readonly class PhotoAnalysisController
{
    public function __construct(private PhotoAnalysisRequests $analysis) {}

    #[HeaderParameter('Idempotency-Key', description: 'Stable explicit analysis intent. Repeat with the same photo and language to reconcile; never automatically start a new paid analysis.', required: true, type: 'string')]
    #[HeaderParameter('X-Account-Scope', description: 'SHA-256 of the expected account UUID.', required: false, type: 'string')]
    public function __invoke(AnalyzePlacePhotoRequest $request): JsonResponse
    {
        $user = $request->user();
        if (! $user instanceof Authenticatable) {
            throw new \Illuminate\Auth\AuthenticationException();
        }
        /** @var array{media_id:string,language:string,waterbody_id?:string|null,casting?:CastingInput} $input */
        $input = $request->validated();

        return OperationResource::accepted($this->analysis->start(
            ActorKey::identifier($user),
            $input['media_id'],
            $input['language'],
            $request->header('Idempotency-Key', ''),
            $input['waterbody_id'] ?? null,
            $input['casting'] ?? null,
        ));
    }
}
