<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Controllers;

use App\Modules\Auth\Application\LoginWithPassword;
use App\Modules\Auth\Http\Requests\LoginRequest;
use App\Modules\Auth\Http\Resources\SessionResource;

final readonly class LoginController
{
    public function __construct(private LoginWithPassword $login) {}

    /**
     * Sign in with email and password.
     *
     * @unauthenticated
     */
    public function __invoke(LoginRequest $request): SessionResource
    {
        return new SessionResource(($this->login)(
            $request->email(),
            $request->string('password')->toString(),
            $request->device(),
        ));
    }
}
