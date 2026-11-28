<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Controllers;

use App\Modules\Auth\Application\LoginWithGoogle;
use App\Modules\Auth\Http\Requests\GoogleLoginRequest;
use App\Modules\Auth\Http\Resources\SessionResource;

final readonly class GoogleLoginController
{
    public function __construct(private LoginWithGoogle $login) {}

    /**
     * Sign in (or sign up) with a Google ID token obtained by the app via Google Sign-In.
     *
     * @unauthenticated
     */
    public function __invoke(GoogleLoginRequest $request): SessionResource
    {
        return new SessionResource(($this->login)(
            $request->string('id_token')->toString(),
            $request->locale(),
            $request->device(),
        ));
    }
}
