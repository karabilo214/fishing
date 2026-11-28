<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Controllers;

use App\Modules\Auth\Application\EmailVerification;
use App\Modules\Auth\Http\CurrentSession;
use App\Modules\Auth\Http\Requests\VerifyEmailRequest;
use App\Modules\Auth\Http\Resources\AccountResource;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

final readonly class EmailVerificationController
{
    public function __construct(private EmailVerification $verification) {}

    /**
     * Confirm the email address with the six-digit code.
     */
    public function verify(VerifyEmailRequest $request): AccountResource
    {
        $user = CurrentSession::user($request);
        $this->verification->verify($user, $request->string('code')->toString());

        return new AccountResource($user);
    }

    /**
     * Send a new verification code. The previous code stops working.
     */
    public function resend(Request $request): Response
    {
        $this->verification->resend(CurrentSession::user($request));

        return response()->noContent(202);
    }
}
