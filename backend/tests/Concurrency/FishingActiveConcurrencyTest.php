<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use Illuminate\Foundation\Testing\DatabaseMigrations;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Symfony\Component\Process\Process;
use Tests\TestCase;

pest()->extend(TestCase::class)->use(DatabaseMigrations::class);

it('serializes independent devices into one active owner record without overwriting the loser', function (): void {
    $owner = User::factory()->create();
    $directory = sys_get_temp_dir() . '/fishing-active-' . Str::uuid();
    mkdir($directory, 0700);
    $connection = config('database.connections.pgsql');
    $environment = ['APP_ENV' => 'testing', 'DB_CONNECTION' => 'pgsql', 'DB_DATABASE' => DB::connection()->getDatabaseName(), 'DB_URL' => '', 'DB_HOST' => (string) $connection['host'], 'DB_PORT' => (string) $connection['port'], 'DB_USERNAME' => (string) $connection['username'], 'DB_PASSWORD' => (string) $connection['password'], 'CACHE_STORE' => 'array', 'QUEUE_CONNECTION' => 'sync', 'SENTRY_LARAVEL_DSN' => '', 'SENTRY_DSN' => '', 'APP_CONFIG_CACHE' => $directory . '/unused.php'];
    $workers = [];
    try {
        for ($i = 0; $i < 2; $i++) {
            $worker = new Process([PHP_BINARY, base_path('tests/Support/FishingSessions/active_worker.php'), $owner->id, (string) Str::uuid(), $directory . '/' . $i, $directory . '/go'], base_path(), $environment);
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
        sort($outcomes);
        expect($outcomes)->toBe(['applied', 'conflict']);
        expect(DB::table('fishing_sessions')->where('user_id', $owner->id)->whereNull('ended_at')->count())->toBe(1);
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
