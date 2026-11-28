<?php

declare(strict_types=1);

namespace App\Modules\Admin\Http\Controllers;

use App\Modules\Admin\Application\AdminAuthentication;
use App\Modules\Admin\Domain\AdminErrorCode;
use App\Modules\Admin\Http\CurrentAdmin;
use App\Modules\Admin\Http\Resources\AdminResource;
use App\Shared\Contracts\Audit\AuditTrail;
use Illuminate\Contracts\Hashing\Hasher;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Validation\Rules\Password;

final readonly class AuthController
{
    public function __construct(private AdminAuthentication $authentication) {}

    /**
     * Step 1: email and password. Answers which second step follows.
     */
    public function login(Request $request): JsonResponse
    {
        $request->validate([
            'email' => ['required', 'string', 'max:255'],
            'password' => ['required', 'string', 'max:255'],
        ]);

        $next = $this->authentication->attemptPassword(
            $request->session(),
            $request->string('email')->toString(),
            $request->string('password')->toString(),
        );

        return new JsonResponse(['data' => ['next' => $next]]);
    }

    /**
     * Authenticator enrolment (first sign-in): secret and otpauth URL for the QR code.
     */
    public function setup(Request $request): JsonResponse
    {
        return new JsonResponse(['data' => $this->authentication->setup($request->session())]);
    }

    /**
     * Step 2: the six-digit code from the authenticator app.
     */
    public function twoFactor(Request $request): AdminResource
    {
        $request->validate(['code' => ['required', 'string', 'digits:6']]);

        return new AdminResource($this->authentication->completeTwoFactor($request->session(), $request->string('code')->toString()));
    }

    public function me(Request $request): AdminResource
    {
        return new AdminResource(CurrentAdmin::of($request));
    }

    public function logout(Request $request): Response
    {
        $this->authentication->logout($request->session());

        return response()->noContent();
    }

    public function changePassword(Request $request, Hasher $hasher, AuditTrail $audit): Response
    {
        $request->validate([
            'current_password' => ['required', 'string'],
            'password' => ['required', 'string', Password::min(12)->uncompromised(), 'different:current_password'],
        ]);
        $admin = CurrentAdmin::of($request);

        if (! $hasher->check($request->string('current_password')->toString(), $admin->password)) {
            throw AdminErrorCode::InvalidCredentials->exception();
        }

        $admin->password = $request->string('password')->toString();
        $admin->save();
        $audit->record('admin.password.changed', 'admin', $admin->id);

        return response()->noContent();
    }
}
