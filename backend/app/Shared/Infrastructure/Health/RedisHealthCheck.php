<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Health;

use App\Shared\Contracts\Health\HealthCheck;
use Illuminate\Contracts\Redis\Factory as RedisFactory;

final readonly class RedisHealthCheck implements HealthCheck
{
    public function __construct(private RedisFactory $redis) {}

    public function name(): string
    {
        return 'redis';
    }

    public function check(): void
    {
        $this->redis->connection()->command('ping');
    }
}
