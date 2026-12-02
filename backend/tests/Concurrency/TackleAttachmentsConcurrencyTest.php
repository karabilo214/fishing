<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Media\Application\MediaStore;
use App\Modules\Media\Domain\CleanPhoto;
use App\Modules\Tackle\Application\TackleStore;
use Illuminate\Database\Events\QueryExecuted;
use Illuminate\Foundation\Testing\DatabaseMigrations;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Symfony\Component\Process\Process;
use Tests\TestCase;

pest()->extend(TestCase::class)->use(DatabaseMigrations::class);

it('serializes shared-photo deletion against a genuinely concurrent attachment', function (bool $deleteFirst): void {
    Storage::fake('media-private');
    $owner = User::factory()->create();
    $photoId = (string) Str::uuid();
    $photo = new CleanPhoto('synthetic', 'image/jpeg', 1, 1);
    app(MediaStore::class)->upload($owner->id, $photoId, 'tackle', str_repeat('a', 64), str_repeat('b', 64), $photo, $photo);
    $store = app(TackleStore::class);
    $firstId = (string) Str::uuid();
    $secondId = (string) Str::uuid();
    $first = $store->create($owner->id, $firstId, ['name' => 'First gear', 'category' => 'rods', 'photo_ids' => [$photoId]])['record'];
    $directory = sys_get_temp_dir() . '/tackle-attachments-' . Str::uuid();
    mkdir($directory, 0700);
    $connection = config('database.connections.pgsql');
    $environment = ['APP_ENV' => 'testing', 'DB_CONNECTION' => 'pgsql', 'DB_DATABASE' => DB::connection()->getDatabaseName(),
        'DB_URL' => '', 'DB_HOST' => (string) $connection['host'], 'DB_PORT' => (string) $connection['port'],
        'DB_USERNAME' => (string) $connection['username'], 'DB_PASSWORD' => (string) $connection['password'],
        'CACHE_STORE' => 'array', 'QUEUE_CONNECTION' => 'sync', 'SENTRY_LARAVEL_DSN' => '', 'SENTRY_DSN' => '', 'APP_CONFIG_CACHE' => $directory . '/unused.php'];
    $ready = $directory . '/ready';
    $worker = new Process([PHP_BINARY, base_path('tests/Support/Tackle/attachment_worker.php'), $ready, $deleteFirst ? 'attach' : 'delete', $owner->id, $deleteFirst ? $secondId : $firstId, $photoId, (string) $first['version']], base_path(), $environment);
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
        do {
            if (! $worker->isRunning()) {
                test()->fail('Attachment worker exited before taking the lock: ' . $worker->getOutput());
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
        expect($blocked)->toBeTrue('The independent worker must wait for the actual Media control transaction');
    });
    try {
        if ($deleteFirst) {
            $result = $store->delete($owner->id, $firstId, $first['version'], true);
            expect($result['deleted_photo_ids'])->toBe([$photoId]);
        } else {
            $store->create($owner->id, $secondId, ['name' => 'Second gear', 'category' => 'hooks', 'photo_ids' => [$photoId]]);
        }
        expect($started)->toBeTrue();
        expect($worker->wait())->toBe(0, $worker->getOutput());
        if ($deleteFirst) {
            expect($worker->getOutput())->toBe('rejected');
            expect(DB::table('user_tackle')->where('id', $secondId)->exists())->toBeFalse();
        } else {
            $outcome = json_decode($worker->getOutput(), true, flags: JSON_THROW_ON_ERROR);
            expect($outcome['deleted_photo_ids'])->toBe([]);
            expect($outcome['retained_photo_ids'])->toBe([$photoId]);
            expect(app(MediaStore::class)->owns($owner->id, $photoId))->toBeTrue();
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
})->with(['delete wins' => [true], 'attachment wins' => [false]]);
