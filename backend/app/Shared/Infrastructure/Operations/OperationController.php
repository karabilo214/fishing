<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Operations;

use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use App\Shared\Infrastructure\Http\AccountRequestScope;
use App\Shared\Security\ActorKey;
use Dedoc\Scramble\Attributes\HeaderParameter;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Http\Request;

final readonly class OperationController
{
    /**
     * Status and result of an asynchronous operation.
     *
     * Poll until status is "succeeded" or "failed". Only the owner can see an operation.
     */
    #[HeaderParameter('X-Account-Scope', description: 'Optional SHA-256 of the expected account UUID.', required: false, type: 'string')]
    public function show(Request $request, string $operation): OperationResource
    {
        $user = $request->user();

        if (! $user instanceof Authenticatable) {
            throw new AuthenticationException();
        }

        if (! AccountRequestScope::matches($request, ActorKey::identifier($user))) {
            throw ApiException::of(ErrorCode::Forbidden);
        }

        return new OperationResource(
            Operation::query()->where('user_id', ActorKey::identifier($user))->findOrFail($operation),
        );
    }
}
