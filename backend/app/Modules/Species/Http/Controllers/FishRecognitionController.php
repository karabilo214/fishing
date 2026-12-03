<?php

declare(strict_types=1);

namespace App\Modules\Species\Http\Controllers;

use App\Modules\Species\Application\Recognition\RecognitionRequests;
use App\Modules\Species\Http\Requests\RecognizeFishRequest;
use App\Shared\Infrastructure\Operations\OperationResource;
use App\Shared\Security\ActorKey;
use Dedoc\Scramble\Attributes\HeaderParameter;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Http\JsonResponse;

final readonly class FishRecognitionController
{
    #[HeaderParameter('Idempotency-Key', description: 'Required stable key for the same photo, language and normalized reference.', required: true, type: 'string')]
    #[HeaderParameter('X-Account-Scope', description: 'Optional SHA-256 of expected account UUID.', required: false, type: 'string')]
    public function __invoke(RecognizeFishRequest $request, RecognitionRequests $recognition): JsonResponse
    {
        $user = $request->user();
        if (!$user instanceof Authenticatable) {
            throw new AuthenticationException();
        }
        return OperationResource::accepted($recognition->start(ActorKey::identifier($user), $request->string('media_id')->toString(), $request->string('language')->toString(), $request->header('Idempotency-Key', ''), $request->reference()));
    }
}
