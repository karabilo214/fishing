<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Controllers;

use App\Modules\Auth\Application\SessionManager;
use App\Modules\Auth\Http\Requests\RefreshTokenRequest;
use App\Modules\Auth\Http\Resources\SessionResource;

final readonly class RefreshTokenController
{
    public function __construct(private SessionManager $sessions) {}

    /**
     * Exchange a refresh token for a new token pair.
     *
     * The refresh token is single use: store the new one immediately. The app must not send
     * parallel refresh requests; reuse of an old refresh token revokes the device session.
     *
     * @unauthenticated
     */
    public function __invoke(RefreshTokenRequest $request): SessionResource
    {
        return new SessionResource($this->sessions->refresh($request->string('refresh_token')->toString()));
    }
}
