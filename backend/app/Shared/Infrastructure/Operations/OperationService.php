<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Operations;

use App\Shared\Contracts\Operations\OperationHandler;
use App\Shared\Contracts\Operations\Operations;
use App\Shared\Contracts\Operations\OperationStatus;
use Illuminate\Contracts\Bus\Dispatcher;
use Illuminate\Contracts\Container\Container;
use LogicException;

final class OperationService implements Operations
{
    /** @var array<string, OperationHandler>|null */
    private ?array $handlers = null;

    public function __construct(
        private readonly Container $container,
        private readonly Dispatcher $bus,
    ) {}

    public function start(string $userId, string $type, array $payload = []): Operation
    {
        $handler = $this->handler($type);

        $operation = Operation::query()->create([
            'user_id' => $userId,
            'type' => $type,
            'status' => OperationStatus::Pending,
            'payload' => $payload,
        ]);

        $this->bus->dispatch((new RunOperation($operation->id))->onQueue($handler->queue())->afterCommit());

        return $operation;
    }

    public function handler(string $type): OperationHandler
    {
        if ($this->handlers === null) {
            $this->handlers = [];

            /** @var iterable<OperationHandler> $tagged */
            $tagged = $this->container->tagged(OperationHandler::TAG);

            foreach ($tagged as $handler) {
                $this->handlers[$handler->type()] = $handler;
            }
        }

        return $this->handlers[$type] ?? throw new LogicException("No handler for operation type [{$type}].");
    }
}
