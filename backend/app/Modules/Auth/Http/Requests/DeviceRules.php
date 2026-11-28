<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Requests;

use App\Modules\Auth\Application\Data\DeviceInfo;

/**
 * Every sign-in request describes the device the session is created for.
 */
trait DeviceRules
{
    /**
     * @return array<string, list<string>>
     */
    protected function deviceRules(): array
    {
        return [
            'device' => ['required', 'array'],
            'device.name' => ['required', 'string', 'max:100'],
            'device.platform' => ['required', 'string', 'in:android'],
            'device.app_version' => ['nullable', 'string', 'max:32'],
        ];
    }

    public function device(): DeviceInfo
    {
        return new DeviceInfo(
            name: $this->string('device.name')->toString(),
            platform: $this->string('device.platform')->toString(),
            appVersion: $this->filled('device.app_version') ? $this->string('device.app_version')->toString() : null,
        );
    }
}
