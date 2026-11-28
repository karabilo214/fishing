<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Audit;

use Illuminate\Database\ConnectionInterface;

/**
 * Read side of the audit log for the admin panel.
 */
final readonly class AuditLogQuery
{
    public function __construct(private ConnectionInterface $db) {}

    /**
     * @return array{items: list<array<string, mixed>>, next_cursor: ?string}
     */
    public function search(?string $action, ?string $actorId, ?string $subjectId, ?string $cursor, int $limit): array
    {
        $query = $this->db->table('audit_logs')->orderByDesc('created_at')->orderByDesc('id');

        if ($action !== null && $action !== '') {
            $query->where('action', 'like', str_replace(['%', '_'], ['\\%', '\\_'], $action) . '%');
        }
        if ($actorId !== null && $actorId !== '') {
            $query->where('actor_id', $actorId);
        }
        if ($subjectId !== null && $subjectId !== '') {
            $query->where('subject_id', $subjectId);
        }

        $page = $query->cursorPaginate($limit, ['*'], 'cursor', $cursor);
        $items = [];

        foreach ($page->items() as $row) {
            /** @var object{id: string, action: string, actor_type: ?string, actor_id: ?string, subject_type: ?string, subject_id: ?string, context: string, ip_address: ?string, request_id: ?string, created_at: string} $row */
            $items[] = [
                'id' => $row->id,
                'action' => $row->action,
                'actor_type' => $row->actor_type !== null ? class_basename($row->actor_type) : null,
                'actor_id' => $row->actor_id,
                'subject_type' => $row->subject_type,
                'subject_id' => $row->subject_id,
                'context' => json_decode($row->context, true),
                'ip_address' => $row->ip_address,
                'request_id' => $row->request_id,
                'created_at' => $row->created_at,
            ];
        }

        return ['items' => $items, 'next_cursor' => $page->nextCursor()?->encode()];
    }
}
