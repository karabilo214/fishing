<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Controllers;

use App\Modules\Auth\Application\SessionManager;
use App\Modules\Auth\Domain\Models\Device;
use App\Modules\Auth\Http\CurrentSession;
use App\Modules\Auth\Http\Resources\DeviceResource;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;
use Illuminate\Http\Response;

final readonly class DeviceController
{
    public function __construct(private SessionManager $sessions) {}

    /**
     * Devices where the account is signed in.
     */
    public function index(Request $request): AnonymousResourceCollection
    {
        $current = CurrentSession::device($request)->id;

        $devices = CurrentSession::user($request)->devices()
            ->whereNull('revoked_at')
            ->latest('last_used_at')
            ->get()
            ->map(fn(Device $device): DeviceResource => new DeviceResource($device, $current));

        return DeviceResource::collection($devices);
    }

    /**
     * Sign out a device (revoke its session).
     */
    public function destroy(Request $request, string $device): Response
    {
        // Only the caller's own devices are visible: any other id is simply "not found".
        $owned = CurrentSession::user($request)->devices()->whereNull('revoked_at')->findOrFail($device);

        $this->sessions->revoke($owned);

        return response()->noContent();
    }
}
