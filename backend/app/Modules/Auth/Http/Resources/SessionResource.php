<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Resources;

use App\Modules\Auth\Application\Data\IssuedSession;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * @property IssuedSession $resource
 */
final class SessionResource extends JsonResource
{
    public function __construct(IssuedSession $session)
    {
        parent::__construct($session);
    }

    /**
     * @return array<string, mixed>
     */
    public function toArray(Request $request): array
    {
        $session = $this->resource;

        return [
            'token_type' => 'Bearer',
            'access_token' => $session->accessToken,
            'access_token_expires_at' => $session->accessTokenExpiresAt->format(DATE_ATOM),
            'refresh_token' => $session->refreshToken,
            'refresh_token_expires_at' => $session->refreshTokenExpiresAt->format(DATE_ATOM),
            'device_id' => $session->device->id,
            // True when signing in cancelled a pending account deletion: tell the user.
            'account_deletion_cancelled' => $session->deletionCancelled,
            'user' => new AccountResource($session->user),
        ];
    }
}
