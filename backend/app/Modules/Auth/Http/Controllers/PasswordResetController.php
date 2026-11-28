<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Controllers;

use App\Modules\Auth\Application\PasswordReset;
use App\Modules\Auth\Http\Requests\ForgotPasswordRequest;
use App\Modules\Auth\Http\Requests\ResetPasswordRequest;
use Illuminate\Http\Response;

final readonly class PasswordResetController
{
    public function __construct(private PasswordReset $reset) {}

    /**
     * Request a password reset code by email.
     *
     * Always answers 202, whether or not the address is registered.
     *
     * @unauthenticated
     */
    public function forgot(ForgotPasswordRequest $request): Response
    {
        $this->reset->request($request->email());

        return response()->noContent(202);
    }

    /**
     * Set a new password with the code. Signs the account out on all devices.
     *
     * @unauthenticated
     */
    public function reset(ResetPasswordRequest $request): Response
    {
        $this->reset->reset(
            $request->email(),
            $request->string('code')->toString(),
            $request->string('password')->toString(),
        );

        return response()->noContent();
    }
}
