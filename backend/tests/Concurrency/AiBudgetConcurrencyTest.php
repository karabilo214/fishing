<?php

declare(strict_types=1);

use Illuminate\Foundation\Testing\DatabaseMigrations;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Symfony\Component\Process\Process;
use Tests\TestCase;

pest()->extend(TestCase::class)->use(DatabaseMigrations::class);

/** @return list<string> */
function raceBudgetWorkers(): array
{
    $directory = sys_get_temp_dir() . '/budget-race-' . Str::uuid();
    mkdir($directory, 0700);
    $barrier = $directory . '/go';
    $connection = config('database.connections.pgsql');
    $environment = ['APP_ENV' => 'testing','DB_CONNECTION' => 'pgsql','DB_DATABASE' => DB::connection()->getDatabaseName(),
        'DB_URL' => '','DB_HOST' => (string) $connection['host'],'DB_PORT' => (string) $connection['port'],
        'DB_USERNAME' => (string) $connection['username'],'DB_PASSWORD' => (string) $connection['password'],
        'CACHE_STORE' => 'array','QUEUE_CONNECTION' => 'sync','SENTRY_LARAVEL_DSN' => '','SENTRY_DSN' => '',
        'APP_CONFIG_CACHE' => $directory . '/unused-config.php'];
    $workers = [];
    try {
        foreach (range(0, 7) as $index) {
            $worker = new Process([PHP_BINARY,base_path('tests/Support/budget_worker.php'),$barrier,$directory . '/' . $index], base_path(), $environment);
            $worker->setTimeout(30);
            $worker->start();
            $workers[] = $worker;
        }
        $deadline = microtime(true) + 20;
        do {
            $ready = true;
            foreach ($workers as $index => $worker) {
                if (! is_file($directory . '/' . $index)) {
                    $ready = false;
                }
                if (! $worker->isRunning()) {
                    test()->fail('Budget worker exited before the race barrier: ' . $worker->getOutput());
                }
            }
            if ($ready) {
                break;
            }
            usleep(10000);
        } while (microtime(true) < $deadline);
        expect($ready)->toBeTrue('All separate database sessions must reach the barrier');
        $sessions = [];
        foreach (array_keys($workers) as $index) {
            $pid = trim((string) file_get_contents($directory . '/' . $index));
            expect(ctype_digit($pid))->toBeTrue();
            $sessions[] = $pid;
        }
        expect(array_unique($sessions))->toHaveCount(count($workers));
        touch($barrier);
        $result = [];
        foreach ($workers as $worker) {
            $exit = $worker->wait();
            expect($exit)->toBe(0, 'Budget worker: ' . $worker->getOutput());
            $result[] = $worker->getOutput();
        }
        return $result;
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
}

it('allows only one of eight independent PostgreSQL sessions to reserve the last budget unit', function (): void {
    expect(DB::connection()->getDatabaseName())->toBe('fishing_testing');
    Tests\Support\AiGatewayFixture::register(Tests\Support\AiGatewayFixture::manifest());
    $results = raceBudgetWorkers();
    $counts = array_count_values($results);
    expect($counts['limited'] ?? 0)->toBe(7)->and($counts['reserved'] ?? 0)->toBe(1);
    expect(DB::table('ai_budget_reservations')->count())->toBe(1);
});
