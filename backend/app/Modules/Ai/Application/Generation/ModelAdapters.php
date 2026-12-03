<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Generation;

use App\Shared\Contracts\Ai\AiModelAdapter;
use App\Shared\Contracts\Ai\AiTaskAdapterRevision;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use LogicException;

final readonly class ModelAdapters
{
    /** @var array<string, AiModelAdapter> */
    private array $adapters;

    /** @param iterable<AiModelAdapter> $adapters */
    public function __construct(iterable $adapters)
    {
        $registered = [];
        foreach ($adapters as $adapter) {
            $provider = $adapter->provider();
            if ($provider === '' || isset($registered[$provider])) {
                throw new LogicException('Duplicate or invalid AI provider adapter.');
            }
            $registered[$provider] = $adapter;
        }
        $this->adapters = $registered;
    }

    /** @return list<array{id:string,available:bool}> */
    public function statuses(): array
    {
        return array_values(array_map(static fn(AiModelAdapter $adapter): array => ['id' => $adapter->provider(), 'available' => $adapter->available()], $this->adapters));
    }

    public function for(string $provider): ?AiModelAdapter
    {
        $adapter = $this->adapters[$provider] ?? null;
        return $adapter !== null && $adapter->available() ? $adapter : null;
    }

    public function revision(string $provider): ?string
    {
        return ($this->adapters[$provider] ?? null)?->revision();
    }
    public function configurationRevision(AiTaskConfiguration $configuration): ?string
    {
        $adapter = $this->adapters[$configuration->provider] ?? null;
        return $adapter instanceof AiTaskAdapterRevision ? $adapter->revisionFor($configuration) : $adapter?->revision();
    }
}
