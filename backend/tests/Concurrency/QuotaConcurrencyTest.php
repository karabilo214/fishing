<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Quota\Application\QuotaService;
use App\Shared\Contracts\Operations\OperationStatus;
use App\Shared\Contracts\Quota\QuotaCharge;
use App\Shared\Infrastructure\Operations\Operation;
use Illuminate\Foundation\Testing\DatabaseMigrations;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Symfony\Component\Process\Process;
use Tests\TestCase;

pest()->extend(TestCase::class)->use(DatabaseMigrations::class);

/** @param list<string> $operationIds @return list<string> */
function raceQuotaWorkers(string $mode, string $userId, array $operationIds): array
{
    $directory = sys_get_temp_dir() . '/quota-race-' . Str::uuid();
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
        foreach ($operationIds as $index => $operationId) {
            $worker = new Process([PHP_BINARY,base_path('tests/Support/quota_worker.php'),$mode,$userId,$operationId,$barrier,$directory . '/' . $index], base_path(), $environment);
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
                    test()->fail('Quota worker exited before the race barrier: ' . $worker->getOutput());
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
            expect($exit)->toBe(0, 'Quota worker: ' . $worker->getOutput());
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

beforeEach(function (): void {
    Carbon\CarbonImmutable::setTestNow();
    expect(DB::connection()->getDatabaseName())->toBe('fishing_testing');
    $this->user = User::factory()->create();
    $this->quotas = app(QuotaService::class);
    $now = new DateTimeImmutable('now', new DateTimeZone('UTC'));
    $this->quotas->allocate((string) Str::uuid(), $this->user->id, 'test.race', 1, $now->modify('-1 hour'), $now->modify('+1 hour'));
});

it('lets only one of eight concurrent operations reserve the final unit (AC-023)', function (): void {
    $ids = [];
    for ($i = 0; $i < 8; $i++) {
        $ids[] = Operation::query()->create(['user_id' => $this->user->id,'type' => 'test.race','status' => OperationStatus::Pending,'payload' => []])->id;
    }
    $results = array_count_values(raceQuotaWorkers('reserve', $this->user->id, $ids));
    expect($results)->toMatchArray(['reserved' => 1,'quota_exhausted' => 7]);
    $balance = $this->quotas->balancesFor($this->user->id)[0];
    expect($balance->availableUnits())->toBe(0)->and($balance->reservedUnits)->toBe(1)->and($balance->consumedUnits)->toBe(0)
        ->and(DB::table('quota_reservations')->count())->toBe(1);
});

it('commits one unit once when eight independent workers repeat the same commit (AC-005)', function (): void {
    $operation = Operation::query()->create(['user_id' => $this->user->id,'type' => 'test.race','status' => OperationStatus::Pending,'payload' => []]);
    $this->quotas->reserve($this->user->id, $operation->id, new QuotaCharge('test.race', 1));
    $this->quotas->processing($this->user->id, $operation->id);
    $this->quotas->validated($this->user->id, $operation->id);
    expect(raceQuotaWorkers('commit', $this->user->id, array_fill(0, 8, $operation->id)))->toBe(array_fill(0, 8, 'committed'));
    $balance = $this->quotas->balancesFor($this->user->id)[0];
    expect($balance->consumedUnits)->toBe(1)->and($balance->reservedUnits)->toBe(0)
        ->and(DB::table('quota_ledger')->where('event', 'COMMITTED')->count())->toBe(1);
});


it('starts and charges one logical operation across eight processes with the same durable key', function (): void {
    $key = (string) Str::uuid();
    $results = raceQuotaWorkers('start', $this->user->id, array_fill(0, 8, $key));
    expect(array_unique($results))->toHaveCount(1)
        ->and(Operation::query()->count())->toBe(1)
        ->and(DB::table('quota_reservations')->count())->toBe(1)
        ->and($this->quotas->balancesFor($this->user->id)[0]->consumedUnits)->toBe(1)
        ->and($this->quotas->balancesFor($this->user->id)[0]->reservedUnits)->toBe(0);
});
