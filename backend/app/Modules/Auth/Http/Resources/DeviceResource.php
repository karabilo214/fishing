<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Resources;

use App\Modules\Auth\Domain\Models\Device;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * @property Device $resource
 */
final class DeviceResource extends JsonResource
{
    public function __construct(Device $device, private readonly ?string $currentDeviceId = null)
    {
        parent::__construct($device);
    }

    /**
     * @return array<string, mixed>
     */
    public function toArray(Request $request): array
    {
        return [
            'id' => $this->resource->id,
            'name' => $this->resource->name,
            'platform' => $this->resource->platform,
            'app_version' => $this->resource->app_version,
            'last_used_at' => $this->resource->last_used_at?->format(DATE_ATOM),
            'created_at' => $this->resource->created_at->format(DATE_ATOM),
            'current' => $this->resource->id === $this->currentDeviceId,
        ];
    }
}
