<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Workloads;

use App\Shared\Contracts\Operations\OperationHandler;
use App\Shared\Contracts\Providers\ProviderCircuit;
use App\Shared\Contracts\Workloads\WorkloadMetrics;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Contracts\Config\Repository as Config;
use Illuminate\Contracts\Container\Container;
use Illuminate\Database\Connection;
use Illuminate\Database\Query\Builder;

final readonly class AiWorkload implements WorkloadMetrics
{
    public function __construct(private Connection $db, private Container $container, private Config $config, private ProviderCircuit $circuit) {}

    /** Called under the operation creation transaction and after checking idempotency. */
    public function admit(): void
    {
        $this->db->selectOne("SELECT pg_advisory_xact_lock(hashtext('fishtactix-ai-queue-admission'))");
        if ($this->active()->count() >= max(0, $this->config->integer('workloads.ai_pending_and_running_limit'))) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
    }

    public function workloadMetrics(): array
    {
        $row = $this->active()->selectRaw(<<<'SQL'
            count(*) FILTER (WHERE status = 'pending') AS pending,
            count(*) FILTER (WHERE status = 'running') AS running,
            coalesce(extract(epoch from now() - min(created_at) FILTER (WHERE status = 'pending')), 0)::bigint AS oldest_pending
            SQL)->first();
        $row = (array) $row;
        $failed = $this->operations()->where('status', 'failed')->where('updated_at', '>=', now()->subHour())->count();

        $openai = $this->circuit->isOpen('ai:openai');
        $anthropic = $this->circuit->isOpen('ai:anthropic');
        return ['ai' => [
            'circuit_open' => $openai || $anthropic,
            'openai_circuit_open' => $openai,
            'anthropic_circuit_open' => $anthropic,
            'pending' => is_numeric($row['pending'] ?? null) ? (int) $row['pending'] : 0,
            'running' => is_numeric($row['running'] ?? null) ? (int) $row['running'] : 0,
            'oldest_pending_seconds' => is_numeric($row['oldest_pending'] ?? null) ? max(0, (int) $row['oldest_pending']) : 0,
            'failed_last_hour' => $failed,
            'limit' => max(0, $this->config->integer('workloads.ai_pending_and_running_limit')),
        ]];
    }

    private function active(): Builder
    {
        return $this->operations()->whereIn('status', ['pending', 'running']);
    }

    private function operations(): Builder
    {
        /** @var iterable<OperationHandler> $handlers */
        $handlers = $this->container->tagged(OperationHandler::TAG);
        $types = [];
        foreach ($handlers as $handler) {
            if ($handler->queue() === 'ai') {
                $types[] = $handler->type();
            }
        }

        return $this->db->table('operations')->useWritePdo()->whereIn('type', $types);
    }
}
