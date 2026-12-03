<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\FishingSessions\Application\FishingHistory;
use App\Modules\FishingSessions\Application\Sync\SessionSyncEntity;
use App\Shared\Contracts\Sync\SyncChange;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncResult;
use App\Shared\Infrastructure\Sync\SyncService;
use Illuminate\Foundation\Testing\DatabaseMigrations;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Symfony\Component\Process\Process;
use Tests\TestCase;

pest()->extend(TestCase::class)->use(DatabaseMigrations::class);

it('never advances pull past a parent update committed between parent and child entity reads', function (): void {
    $owner = User::factory()->create();
    $sessionId = (string) Str::uuid();
    $eventId = (string) Str::uuid();
    $wire = json_decode(file_get_contents(base_path('tests/Fixtures/fishing-sync-v1.json')), true, flags: JSON_THROW_ON_ERROR)['session'];
    $wire['session']['owner_id'] = $owner->id;
    $wire['session']['id'] = $sessionId;
    app(FishingHistory::class)->apply($owner->id, 'fishing_session', $sessionId, null, $wire);
    $directory = sys_get_temp_dir() . '/fishing-pull-' . Str::uuid();
    mkdir($directory, 0700);
    $connection = config('database.connections.pgsql');
    $environment = ['APP_ENV' => 'testing', 'DB_CONNECTION' => 'pgsql', 'DB_DATABASE' => DB::connection()->getDatabaseName(), 'DB_URL' => '', 'DB_HOST' => (string) $connection['host'], 'DB_PORT' => (string) $connection['port'], 'DB_USERNAME' => (string) $connection['username'], 'DB_PASSWORD' => (string) $connection['password'], 'CACHE_STORE' => 'array', 'QUEUE_CONNECTION' => 'sync', 'SENTRY_LARAVEL_DSN' => '', 'SENTRY_DSN' => '', 'APP_CONFIG_CACHE' => $directory . '/unused.php'];
    $worker = new Process([PHP_BINARY, base_path('tests/Support/FishingSessions/pull_worker.php'), $owner->id, $sessionId, $eventId, $directory . '/ready', $directory . '/committed'], base_path(), $environment);
    $worker->setTimeout(30);
    $parentPid = DB::selectOne('SELECT pg_backend_pid() AS id', [], false)->id;
    $gate = new class (app(SessionSyncEntity::class), $worker, $directory, $parentPid) implements SyncEntity {
        private bool $started = false;

        public bool $writerBlocked = false;

        public function __construct(private SessionSyncEntity $session, private Process $worker, private string $directory, private int $parentPid) {}

        public function name(): string
        {
            return 'fishing_session';
        }

        /** @return list<SyncChange> */
        public function changes(string $userId, int $afterSeq, int $limit): array
        {
            $parents = $this->session->changes($userId, $afterSeq, $limit);
            if ($this->started) {
                return $parents;
            }
            $this->started = true;
            $this->worker->start();
            $deadline = microtime(true) + 15;
            do {
                // Observe either a real commit (the old race) or a real database lock wait.
                // Waiting for process completion here would deadlock a correctly coherent pull.
                if (is_file($this->directory . '/committed')) {
                    return $parents;
                }
                if (is_file($this->directory . '/ready')) {
                    $child = trim(file_get_contents($this->directory . '/ready'));
                    if (ctype_digit($child)) {
                        $blocked = DB::selectOne('SELECT CAST(? AS integer) = ANY(pg_blocking_pids(CAST(? AS integer))) AS waiting', [$this->parentPid, $child]);
                        if ($blocked?->waiting === true) {
                            $this->writerBlocked = true;
                            return $parents;
                        }
                    }
                }
                if (! $this->worker->isRunning()) {
                    throw new RuntimeException('Synthetic pull worker exited before commit or lock wait: ' . $this->worker->getOutput());
                }
                usleep(10000);
            } while (microtime(true) < $deadline);
            throw new RuntimeException('Synthetic pull worker did not reach commit or database lock wait.');
        }

        public function apply(string $userId, SyncOperation $operation): SyncResult
        {
            return $this->session->apply($userId, $operation);
        }
    };
    // Replacing this entity's reader preserves its original position before fishing_event.
    $this->app->instance('test.fishing_pull_gate', $gate);
    $this->app->tag(['test.fishing_pull_gate'], SyncEntity::TAG);
    $sync = new SyncService($this->app, DB::connection());
    try {
        $first = $sync->pull($owner->id, 0, 200);
        expect($worker->wait())->toBe(0, $worker->getOutput());
        expect($worker->getOutput())->toBe('committed');
        $next = $sync->pull($owner->id, $first['cursor'], 200);
        $firstParents = array_values(array_filter($first['changes'], fn(SyncChange $change): bool => $change->entity === 'fishing_session' && $change->id === $sessionId));
        $firstChildren = array_values(array_filter($first['changes'], fn(SyncChange $change): bool => $change->entity === 'fishing_event' && $change->id === $eventId));
        expect($firstParents)->toHaveCount(1);
        expect($firstChildren !== [] && $firstParents[0]->version === 1)->toBeFalse('A page may not expose the new child while retaining the parent state from before their shared commit.');
        $all = [...$first['changes'], ...$next['changes']];
        $parents = array_values(array_filter($all, fn(SyncChange $change): bool => $change->entity === 'fishing_session' && $change->id === $sessionId && $change->version === 2));
        $children = array_values(array_filter($all, fn(SyncChange $change): bool => $change->entity === 'fishing_event' && $change->id === $eventId));
        expect($parents)->toHaveCount(1, 'The updated parent must remain reachable across the returned cursor.');
        expect($parents[0]->data['session']['ended_at'])->toBe('2026-12-03T11:00:00Z');
        expect($children)->toHaveCount(1);
        expect($gate->writerBlocked)->toBeTrue('A separate PostgreSQL writer waited on this pull, rather than interleaving its entity reads.');
    } finally {
        if ($worker->isRunning()) {
            $worker->stop();
        }
        foreach (glob($directory . '/*') ?: [] as $file) {
            unlink($file);
        }
        rmdir($directory);
    }
});
