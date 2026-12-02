<?php

declare(strict_types=1);

namespace Tests\Support;

use App\Shared\Contracts\Ai\AiModelAdapter;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiModelReply;
use Closure;

/** Test transport with in-memory calls only; never registered in production. */
final class AiGatewayAdapter implements AiModelAdapter
{
    /** @var list<AiModelCall> */
    public array $calls = [];

    /** @param Closure(AiModelCall): AiModelReply $reply */
    public function __construct(private readonly string $providerId, private readonly Closure $reply) {}

    public function provider(): string
    {
        return $this->providerId;
    }

    public function revision(): string
    {
        return 'fixture-adapter/v1';
    }

    public function available(): bool
    {
        return true;
    }

    public function generate(AiModelCall $call): AiModelReply
    {
        $this->calls[] = $call;
        return ($this->reply)($call);
    }
}
