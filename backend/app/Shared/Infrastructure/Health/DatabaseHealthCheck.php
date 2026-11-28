<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Health;

use App\Shared\Contracts\Health\HealthCheck;
use Illuminate\Database\ConnectionInterface;

final readonly class DatabaseHealthCheck implements HealthCheck
{
    public function __construct(private ConnectionInterface $db) {}

    public function name(): string
    {
        return 'database';
    }

    public function check(): void
    {
        $this->db->select('SELECT 1');
    }
}
