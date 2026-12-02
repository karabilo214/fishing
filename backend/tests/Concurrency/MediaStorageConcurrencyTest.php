<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Media\Application\MediaStore;
use App\Modules\Media\Domain\CleanPhoto;
use Illuminate\Database\Events\QueryExecuted;
use Illuminate\Foundation\Testing\DatabaseMigrations;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Symfony\Component\Process\Process;
use Tests\TestCase;

pest()->extend(TestCase::class)->use(DatabaseMigrations::class);

it('serializes independent storage reservations against committed ready bytes and held pending bytes', function (bool $ownerScoped, bool $pending): void {
    expect(DB::connection()->getDatabaseName())->toBe('fishing_testing');
    Storage::fake('media-private');
    $owner = User::factory()->create();
    $other = $ownerScoped ? $owner : User::factory()->create();
    $ownerCap = $ownerScoped ? 10 : 100;
    $globalCap = $ownerScoped ? 100 : 10;
    config(['media.owner_bytes' => $ownerCap, 'media.global_bytes' => $globalCap]);
    $directory = sys_get_temp_dir() . '/media-quota-race-' . Str::uuid();
    mkdir($directory, 0700);
    $connection = config('database.connections.pgsql');
    $environment = ['APP_ENV' => 'testing', 'DB_CONNECTION' => 'pgsql', 'DB_DATABASE' => DB::connection()->getDatabaseName(),
        'DB_URL' => '', 'DB_HOST' => (string) $connection['host'], 'DB_PORT' => (string) $connection['port'],
        'DB_USERNAME' => (string) $connection['username'], 'DB_PASSWORD' => (string) $connection['password'],
        'CACHE_STORE' => 'array', 'QUEUE_CONNECTION' => 'sync', 'SENTRY_LARAVEL_DSN' => '', 'SENTRY_DSN' => '',
        'APP_CONFIG_CACHE' => $directory . '/unused-config.php'];
    $ready = $directory . '/ready';
    $worker = new Process([PHP_BINARY, base_path('tests/Support/Media/quota_worker.php'), $ready, $other->id, (string) Str::uuid(), (string) $ownerCap, (string) $globalCap], base_path(), $environment);
    $worker->setTimeout(30);
    $parent = DB::selectOne('SELECT pg_backend_pid() AS id', [], false);
    $started = false;
    DB::listen(function (QueryExecuted $query) use (&$started, $worker, $ready, $parent): void {
        if ($started || ! str_contains($query->sql, 'media_storage_control') || ! str_contains(strtolower($query->sql), 'for update')) {
            return;
        }
        $started = true;
        $worker->start();
        $deadline = microtime(true) + 15;
        $blocked = false;
        $child = null;
        do {
            if (! $worker->isRunning()) {
                test()->fail('Worker exited before acquiring the actual storage lock: ' . $worker->getOutput());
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
        expect($blocked)->toBeTrue('An independent PostgreSQL session must block on the real storage reservation lock');
        expect((int) $child)->not->toBe($parent->id);
    });
    $photo = new CleanPhoto('12345', 'image/jpeg', 1, 1);
    $store = app(MediaStore::class);
    if ($pending) {
        $disk = Mockery::mock(Illuminate\Contracts\Filesystem\Filesystem::class);
        $disk->shouldReceive('put')->andThrow(new RuntimeException('synthetic write unavailable'));
        $factory = Mockery::mock(Illuminate\Contracts\Filesystem\Factory::class);
        $factory->shouldReceive('disk')->with('media-private')->andReturn($disk);
        $store = new MediaStore(app(Illuminate\Database\ConnectionInterface::class), $factory, app('config'));
    }
    try {
        try {
            $store->upload($owner->id, (string) Str::uuid(), 'fish', str_repeat('a', 64), str_repeat('b', 64), $photo, $photo);
            expect($pending)->toBeFalse();
        } catch (App\Shared\Exceptions\ApiException $e) {
            expect($pending)->toBeTrue();
            expect($e->errorCode)->toBe('service_unavailable');
        }
        expect($started)->toBeTrue();
        expect($worker->wait())->toBe(0, $worker->getOutput());
        expect($worker->getOutput())->toBe('media_storage_quota_exceeded');
        expect(DB::table('media')->count())->toBe(1);
        expect((int) DB::table('media')->sum('occupied_bytes'))->toBe(10);
        expect(DB::table('media')->value('state'))->toBe($pending ? 'pending' : 'ready');
    } finally {
        if ($worker->isRunning()) {
            $worker->stop();
        }
        foreach (glob($directory . '/*') ?: [] as $file) {
            unlink($file);
        }
        rmdir($directory);
    }
})->with(['owner ready' => [true, false], 'owner pending' => [true, true], 'global ready' => [false, false], 'global pending' => [false, true]]);
