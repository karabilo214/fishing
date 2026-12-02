<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Budgets\BudgetSettings;
use Illuminate\Database\Events\QueryExecuted;
use Illuminate\Foundation\Testing\DatabaseMigrations;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Symfony\Component\Process\Process;
use Tests\Support\AiGatewayFixture;
use Tests\TestCase;

pest()->extend(TestCase::class)->use(DatabaseMigrations::class);

it('admits a waiting reserve against the settings committed while its control lock was blocked', function (bool $zero): void {
    expect(DB::connection()->getDatabaseName())->toBe('fishing_testing');
    AiGatewayFixture::register(AiGatewayFixture::manifest());
    $directory = sys_get_temp_dir() . '/budget-configuration-race-' . Str::uuid();
    mkdir($directory, 0700);
    $connection = config('database.connections.pgsql');
    $environment = ['APP_ENV' => 'testing', 'DB_CONNECTION' => 'pgsql', 'DB_DATABASE' => DB::connection()->getDatabaseName(),
        'DB_URL' => '', 'DB_HOST' => (string) $connection['host'], 'DB_PORT' => (string) $connection['port'],
        'DB_USERNAME' => (string) $connection['username'], 'DB_PASSWORD' => (string) $connection['password'],
        'CACHE_STORE' => 'array', 'QUEUE_CONNECTION' => 'sync', 'SENTRY_LARAVEL_DSN' => '', 'SENTRY_DSN' => '',
        'APP_CONFIG_CACHE' => $directory . '/unused-config.php'];
    $ready = $directory . '/ready';
    $worker = new Process([PHP_BINARY, base_path('tests/Support/budget_configuration_worker.php'), $ready], base_path(), $environment);
    $worker->setTimeout(30);
    $parent = DB::selectOne('SELECT pg_backend_pid() AS id', [], false);
    $started = false;
    DB::listen(function (QueryExecuted $query) use (&$started, $worker, $ready, $parent): void {
        if ($started || ! str_contains($query->sql, 'ai_budget_control') || ! str_contains(strtolower($query->sql), 'for update')) {
            return;
        }
        $started = true;
        $worker->start();
        $deadline = microtime(true) + 15;
        $blocked = false;
        $child = null;
        do {
            if (! $worker->isRunning()) {
                test()->fail('Reserve worker exited before waiting for the updater lock: ' . $worker->getOutput());
            }
            if (is_file($ready)) {
                $child = trim((string) file_get_contents($ready));
                if (ctype_digit($child)) {
                    $row = DB::selectOne('SELECT CAST(? AS integer) = ANY(pg_blocking_pids(CAST(? AS integer))) AS waiting', [$parent->id, $child]);
                    $blocked = $row?->waiting === true;
                }
            }
            if ($blocked) {
                break;
            }
            usleep(10000);
        } while (microtime(true) < $deadline);
        expect($blocked)->toBeTrue('The independent reserve must be blocked on the actual updater transaction');
        expect((int) $child)->not->toBe($parent->id);
    });
    try {
        app(BudgetSettings::class)->update(0, [
            'enabled' => true, 'currency' => 'USD', 'daily' => $zero ? '0' : '10', 'monthly' => $zero ? '0' : '10',
            'disabled_tasks' => [], 'estimates' => ['gateway-primary' => ['version' => 'after-lock/v2', 'ceiling' => '2']],
        ], 'Concurrency fixture only');
        expect($started)->toBeTrue();
        expect($worker->wait())->toBe(0, 'Reserve worker: ' . $worker->getOutput());
        $result = json_decode($worker->getOutput(), true, flags: JSON_THROW_ON_ERROR);
        expect(DB::table('ai_budget_control')->where('id', 1)->value('budget_version'))->toBe(1);
        if ($zero) {
            expect($result)->toBe(['state' => 'limited']);
            expect(DB::table('ai_budget_reservations')->count())->toBe(0);
        } else {
            expect($result)->toBe(['state' => 'reserved', 'ceiling' => '2.000000000000000000000000', 'estimate_version' => 'after-lock/v2']);
            expect(DB::table('ai_budget_reservations')->count())->toBe(1);
        }
    } finally {
        if ($worker->isRunning()) {
            $worker->stop();
        }
        foreach (glob($directory . '/*') ?: [] as $file) {
            unlink($file);
        }
        rmdir($directory);
    }
})->with(['zero cap' => [true], 'new estimate' => [false]]);
