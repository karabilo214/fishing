<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Controllers;

use App\Modules\Auth\Application\AccountDeletion;
use App\Modules\Auth\Http\CurrentSession;
use App\Modules\Auth\Http\Requests\ConfirmDeletionRequest;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

final readonly class AccountDeletionController
{
    public function __construct(private AccountDeletion $deletion) {}

    /**
     * Send a six-digit code to confirm account deletion.
     */
    public function code(Request $request): Response
    {
        $this->deletion->sendCode(CurrentSession::user($request));

        return response()->noContent(202);
    }

    /**
     * Confirm account deletion with the code.
     *
     * The account is signed out on all devices and deleted at `scheduled_for`.
     * Signing in again before that date cancels the deletion.
     */
    public function confirm(ConfirmDeletionRequest $request): JsonResponse
    {
        $scheduledFor = $this->deletion->confirm(CurrentSession::user($request), $request->string('code')->toString());

        return new JsonResponse(['data' => ['scheduled_for' => $scheduledFor->toAtomString()]], 202);
    }
}
