<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Audit;

use App\Shared\Contracts\Audit\AuditTrail;
use App\Shared\Security\ActorKey;
use Illuminate\Contracts\Auth\Factory as AuthFactory;
use Illuminate\Contracts\Container\Container;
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
        private Container $container,
    ) {}

    public function record(
        string $action,
        ?string $subjectType = null,
        ?string $subjectId = null,
        array $context = [],
    ): void {
        // Resolved at write time: a long-lived instance must never see a stale request.
        $request = $this->container->make(Request::class);

        // Admin panel requests have a session; their actor is the admin, not an app user.
        $actor = ($request->hasSession() ? $this->auth->guard('admin')->user() : null)
            ?? $this->auth->guard()->user();
        $requestId = $this->context->get('request_id');

        $this->db->table('audit_logs')->insert([
            'id' => (string) Str::uuid(),
            'action' => $action,
            'actor_type' => $actor !== null ? $actor::class : null,
            'actor_id' => $actor !== null ? ActorKey::identifier($actor) : null,
            'subject_type' => $subjectType,
            'subject_id' => $subjectId,
            'context' => json_encode($context, JSON_THROW_ON_ERROR),
            'ip_address' => $request->ip(),
            'request_id' => is_string($requestId) ? $requestId : null,
            'created_at' => now('UTC'),
        ]);
    }
}
