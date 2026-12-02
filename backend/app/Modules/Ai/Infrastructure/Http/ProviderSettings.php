<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Http;

use Illuminate\Contracts\Config\Repository;

final readonly class ProviderSettings
{
    public function __construct(private Repository $config) {}

    public function key(string $provider): ?string
    {
        $settings = $this->config->get('ai.providers.' . $provider);
        if (! is_array($settings) || ($settings['enabled'] ?? null) !== true || ! is_string($settings['api_key'] ?? null)
            || ! preg_match('/^[\x21-\x7e]{1,512}$/D', $settings['api_key']) || ! extension_loaded('curl')) {
            return null;
        }
        return $settings['api_key'];
    }
}
