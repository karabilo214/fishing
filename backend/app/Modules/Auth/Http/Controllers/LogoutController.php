<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Controllers;

use App\Modules\Auth\Application\SessionManager;
use App\Modules\Auth\Http\CurrentSession;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

final readonly class LogoutController
{
    public function __construct(private SessionManager $sessions) {}

    /**
     * Sign out the current device.
     */
    public function __invoke(Request $request): Response
    {
        $this->sessions->revoke(CurrentSession::device($request));

        return response()->noContent();
    }
}
