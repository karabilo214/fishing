<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Shared\Contracts\Audit\AuditTrail;
use Illuminate\Database\QueryException;
use Illuminate\Support\Facades\Context;
use Illuminate\Support\Facades\DB;

it('records the action with actor, subject and request id', function (): void {
    $admin = User::factory()->create();
    $this->actingAs($admin);
    Context::add('request_id', 'req-12345678');

    app(AuditTrail::class)->record('admin.user.blocked', 'user', '42', ['reason' => 'spam']);

    $row = DB::table('audit_logs')->sole();

    expect($row->action)->toBe('admin.user.blocked')
        ->and($row->actor_id)->toBe((string) $admin->getKey())
        ->and($row->subject_type)->toBe('user')
        ->and($row->subject_id)->toBe('42')
        ->and(json_decode($row->context, true))->toBe(['reason' => 'spam'])
        ->and($row->request_id)->toBe('req-12345678');
});

it('records system actions without an actor', function (): void {
    app(AuditTrail::class)->record('system.maintenance');

    expect(DB::table('audit_logs')->sole()->actor_id)->toBeNull();
});

it('is append-only at the database level', function (string $operation): void {
    app(AuditTrail::class)->record('system.maintenance');

    expect(fn() => $operation === 'update'
        ? DB::table('audit_logs')->update(['action' => 'tampered'])
        : DB::table('audit_logs')->delete())
        ->toThrow(QueryException::class, 'append-only');
})->with(['update', 'delete']);
