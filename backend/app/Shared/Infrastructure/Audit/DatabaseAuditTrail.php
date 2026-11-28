<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Audit;

use App\Shared\Contracts\Audit\AuditTrail;
use App\Shared\Security\ActorKey;
use Illuminate\Contracts\Auth\Factory as AuthFactory;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Http\Request;
use Illuminate\Log\Context\Repository as ContextRepository;
use Illuminate\Support\Str;

final readonly class DatabaseAuditTrail implements AuditTrail
{
    public function __construct(
        private ConnectionInterface $db,
        private AuthFactory $auth,
        private ContextRepository $context,
        private Request $request,
    ) {}

    public function record(
        string $action,
        ?string $subjectType = null,
        ?string $subjectId = null,
        array $context = [],
    ): void {
        $actor = $this->auth->guard()->user();
        $requestId = $this->context->get('request_id');

        $this->db->table('audit_logs')->insert([
            'id' => (string) Str::uuid(),
            'action' => $action,
            'actor_type' => $actor !== null ? $actor::class : null,
            'actor_id' => $actor !== null ? ActorKey::identifier($actor) : null,
            'subject_type' => $subjectType,
            'subject_id' => $subjectId,
            'context' => json_encode($context, JSON_THROW_ON_ERROR),
            'ip_address' => $this->request->ip(),
            'request_id' => is_string($requestId) ? $requestId : null,
            'created_at' => now('UTC'),
        ]);
    }
}
