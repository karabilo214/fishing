<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\FishingSessions\Application\FishingHistory;
use Illuminate\Foundation\Testing\DatabaseMigrations;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Symfony\Component\Process\Process;
use Tests\TestCase;

pest()->extend(TestCase::class)->use(DatabaseMigrations::class);

it('keeps the first accepted completion and its receipt under independent PostgreSQL writers', function (): void {
    $owner = User::factory()->create();
    $id = (string) Str::uuid();
    $wire = json_decode(file_get_contents(base_path('tests/Fixtures/fishing-sync-v1.json')), true, flags: JSON_THROW_ON_ERROR)['session'];
    $wire['session']['id'] = $id;
    $wire['session']['owner_id'] = $owner->id;
    $wire['session']['input']['waterbody_id'] = '90000000-0000-4000-8000-000000000001';
    app(FishingHistory::class)->apply($owner->id, 'fishing_session', $id, null, $wire);
    $directory = sys_get_temp_dir() . '/fishing-completion-' . Str::uuid();
    mkdir($directory, 0700);
    $connection = config('database.connections.pgsql');
    $environment = ['APP_ENV' => 'testing', 'DB_CONNECTION' => 'pgsql', 'DB_DATABASE' => DB::connection()->getDatabaseName(), 'DB_URL' => '', 'DB_HOST' => (string) $connection['host'], 'DB_PORT' => (string) $connection['port'], 'DB_USERNAME' => (string) $connection['username'], 'DB_PASSWORD' => (string) $connection['password'], 'CACHE_STORE' => 'array', 'QUEUE_CONNECTION' => 'sync', 'SENTRY_LARAVEL_DSN' => '', 'SENTRY_DSN' => '', 'APP_CONFIG_CACHE' => $directory . '/unused.php'];
    $workers = [];
    try {
        for ($i = 0; $i < 2; $i++) {
            $worker = new Process([PHP_BINARY, base_path('tests/Support/FishingSessions/completion_worker.php'), $owner->id, $id, $directory . '/' . $i, $directory . '/go', $i === 0 ? '2026-12-03T12:00:00Z' : '2026-12-03T11:00:00Z'], base_path(), $environment);
            $worker->setTimeout(30);
            $worker->start();
            $workers[] = $worker;
        }
        $deadline = microtime(true) + 20;
        while (! is_file($directory . '/0') || ! is_file($directory . '/1')) {
            expect(microtime(true))->toBeLessThan($deadline);
            usleep(10000);
        }
        expect(trim(file_get_contents($directory . '/0')))->not->toBe(trim(file_get_contents($directory . '/1')));
        touch($directory . '/go');
        $outcomes = [];
        foreach ($workers as $worker) {
            expect($worker->wait())->toBe(0, $worker->getOutput());
            $outcomes[] = $worker->getOutput();
        }
        $results = array_map(fn(string $output): array => json_decode($output, true, flags: JSON_THROW_ON_ERROR), $outcomes);
        $winner = array_values(array_filter($results, fn(array $result): bool => $result['status'] === 'applied'));
        $loser = array_values(array_filter($results, fn(array $result): bool => $result['status'] === 'conflict'));
        expect($winner)->toHaveCount(1)->and($loser)->toHaveCount(1);
        $saved = app(FishingHistory::class)->get($owner->id, 'fishing_session', $id);
        expect($saved['version'])->toBe(2)
            ->and($saved['session']['ended_at'])->toBe($winner[0]['submitted'])
            ->and($saved['completion_evidence'])->toBe($winner[0]['submitted_evidence'])
            ->and($loser[0]['ended_at'])->toBe($winner[0]['submitted'])
            ->and($loser[0]['completion_evidence'])->toBe($winner[0]['submitted_evidence']);
    } finally {
        foreach ($workers as $worker) {
            if ($worker->isRunning()) {
                $worker->stop();
            }
        }
        foreach (glob($directory . '/*') ?: [] as $file) {
            unlink($file);
        }
        rmdir($directory);
    }
});
