<?php

declare(strict_types=1);

namespace App\Modules\Admin\Http\Controllers;

use App\Shared\Infrastructure\Audit\AuditLogQuery;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

final readonly class AuditLogController
{
    public function __construct(private AuditLogQuery $query) {}

    /**
     * Audit log, newest first. Filters: action prefix, actor id, subject id.
     */
    public function index(Request $request): JsonResponse
    {
        $request->validate([
            'action' => ['nullable', 'string', 'max:128'],
            'actor_id' => ['nullable', 'string', 'max:64'],
            'subject_id' => ['nullable', 'string', 'max:64'],
            'cursor' => ['nullable', 'string', 'max:512'],
            'per_page' => ['nullable', 'integer', 'min:1', 'max:100'],
        ]);

        $text = static fn(string $key): ?string => $request->filled($key) ? $request->string($key)->toString() : null;

        $page = $this->query->search(
            $text('action'),
            $text('actor_id'),
            $text('subject_id'),
            $text('cursor'),
            $request->integer('per_page', 50),
        );

        return new JsonResponse(['data' => $page['items'], 'meta' => ['next_cursor' => $page['next_cursor']]]);
    }
}
