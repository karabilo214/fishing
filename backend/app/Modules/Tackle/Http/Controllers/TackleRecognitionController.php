<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Http\Controllers;

use App\Modules\Tackle\Application\Recognition\RecognitionRequests;
use App\Modules\Tackle\Http\Requests\RecognizeTackleRequest;
use App\Shared\Infrastructure\Operations\OperationResource;
use App\Shared\Security\ActorKey;
use Dedoc\Scramble\Attributes\HeaderParameter;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Http\JsonResponse;

final readonly class TackleRecognitionController
{
    public function __construct(private RecognitionRequests $recognition) {}
    #[HeaderParameter('Idempotency-Key', description: 'Stable explicit analysis intent. Repeat with the same photo and language to reconcile; never automatically start a new paid analysis.', required: true, type: 'string')]
    #[HeaderParameter('X-Account-Scope', description: 'SHA-256 of the expected account UUID.', required: false, type: 'string')]
    public function __invoke(RecognizeTackleRequest $request): JsonResponse
    {
        $user = $request->user();
        if (! $user instanceof Authenticatable) {
            throw new \Illuminate\Auth\AuthenticationException();
        }
        /** @var array{media_id:string,language:string} $input */
        $input = $request->validated();
        return OperationResource::accepted($this->recognition->start(ActorKey::identifier($user), strtolower($input['media_id']), $input['language'], $request->header('Idempotency-Key', '')));
    }
}
