<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Controllers;

use App\Modules\Auth\Application\RegisterUser;
use App\Modules\Auth\Http\Requests\RegisterRequest;
use App\Modules\Auth\Http\Resources\SessionResource;
use Illuminate\Http\JsonResponse;

final readonly class RegisterController
{
    public function __construct(private RegisterUser $register) {}

    /**
     * Register with email and password.
     *
     * Creates the account, signs the device in and sends a six-digit verification code by email.
     * Until the code is confirmed, business endpoints answer 403 auth_email_not_verified.
     *
     * @unauthenticated
     */
    public function __invoke(RegisterRequest $request): JsonResponse
    {
        $session = ($this->register)(
            $request->email(),
            $request->string('password')->toString(),
            $request->locale(),
            $request->device(),
        );

        return (new SessionResource($session))->response()->setStatusCode(201);
    }
}
