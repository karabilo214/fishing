<?php

declare(strict_types=1);

namespace App\Modules\Auth\Domain\Models;

use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Laravel\Sanctum\PersonalAccessToken;

/**
 * Short-lived Sanctum access token bound to a device.
 *
 * @property int $id
 * @property string $device_id
 * @property-read Device $device
 */
final class AccessToken extends PersonalAccessToken
{
    protected $table = 'personal_access_tokens';

    /**
     * @var list<string>
     */
    protected $fillable = ['name', 'token', 'abilities', 'expires_at', 'device_id'];

    /**
     * @return BelongsTo<Device, $this>
     */
    public function device(): BelongsTo
    {
        return $this->belongsTo(Device::class);
    }
}
