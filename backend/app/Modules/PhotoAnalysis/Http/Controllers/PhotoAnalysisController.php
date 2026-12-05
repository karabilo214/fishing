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

/**
 * @phpstan-import-type CastingInput from PhotoAnalysisRequests
 * @phpstan-import-type ActivityInput from PhotoAnalysisRequests
 * @phpstan-import-type DepthBands from PhotoAnalysisRequests
 */
final readonly class PhotoAnalysisController
{
    public function __construct(private PhotoAnalysisRequests $analysis) {}

    #[HeaderParameter('Idempotency-Key', description: 'Stable explicit analysis intent. Repeat with the same photo and language to reconcile; never automatically start a new paid analysis.', required: true, type: 'string')]
    #[HeaderParameter('X-Account-Scope', description: 'SHA-256 of the expected account UUID.', required: false, type: 'string')]
    #[HeaderParameter('X-Casting-Point-Reasons', description: 'Send 1 for point explanations or 2 for structured tackle, retrieve and depth advice when available.', required: false, type: 'string')]
    public function __invoke(AnalyzePlacePhotoRequest $request): JsonResponse
    {
        $user = $request->user();
        if (! $user instanceof Authenticatable) {
            throw new \Illuminate\Auth\AuthenticationException();
        }
        /** @var array{media_id?:string|null,session_id?:string,language:string,target_species?:string,waterbody_id?:string|null,casting?:CastingInput,frame_water_points?:list<array{float|int,float|int}>,activity?:ActivityInput,include_priorities?:bool,depth_bands?:DepthBands,forecast_point?:array{latitude:int|float,longitude:int|float}} $input */
        $input = $request->validated();
        $pointFormat = $request->header('X-Casting-Point-Reasons');

        return OperationResource::accepted($this->analysis->start(
            ActorKey::identifier($user),
            $input['media_id'] ?? null,
            $input['language'],
            $request->header('Idempotency-Key', ''),
            $input['waterbody_id'] ?? null,
            $input['casting'] ?? null,
            $input['activity'] ?? [],
            $input['include_priorities'] ?? false,
            $input['session_id'] ?? null,
            $input['depth_bands'] ?? [],
            $input['forecast_point'] ?? null,
            in_array($pointFormat, ['1', '2'], true),
            $pointFormat === '2',
            $input['target_species'] ?? null,
            $input['frame_water_points'] ?? null,
        ));
    }
}
