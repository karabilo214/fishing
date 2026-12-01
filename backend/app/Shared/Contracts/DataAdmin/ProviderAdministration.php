<?php

declare(strict_types=1);

namespace App\Shared\Contracts\DataAdmin;

/** The provider registry as the admin panel sees and changes it (roadmap 2.5.1). */
interface ProviderAdministration
{
    /** @return list<ProviderStatus> every registered provider, by kind and priority */
    public function providers(): array;

    /** Switches a provider on or off; null for an unknown id. */
    public function setEnabled(string $id, bool $enabled): ?ProviderStatus;
}
