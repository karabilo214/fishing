<?php

declare(strict_types=1);

namespace App\Modules\Provider\Application;

use App\Shared\Contracts\Providers\ImportedDatasetAccess;
use Illuminate\Database\ConnectionInterface;

final readonly class RegisteredDatasetAccess implements ImportedDatasetAccess
{
    public function __construct(private ConnectionInterface $db) {}

    public function allows(string $providerId): bool
    {
        return $this->db->table('data_providers')->where('id', $providerId)->where('enabled', true)->where('commercial_use', true)->exists();
    }
}
