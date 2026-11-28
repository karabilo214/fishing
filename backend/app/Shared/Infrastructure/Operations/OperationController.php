<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Operations;

use App\Shared\Security\ActorKey;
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
    public function show(Request $request, string $operation): OperationResource
    {
        $user = $request->user();

        if (! $user instanceof Authenticatable) {
            throw new AuthenticationException();
        }

        return new OperationResource(
            Operation::query()->where('user_id', ActorKey::identifier($user))->findOrFail($operation),
        );
    }
}
