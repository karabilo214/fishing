<?php

declare(strict_types=1);

if (getenv('APP_ENV') !== 'testing' || getenv('DB_DATABASE') !== 'fishing_testing') {
    exit(2);
}
try {
    require dirname(__DIR__, 3) . '/vendor/autoload.php';
    $app = require dirname(__DIR__, 3) . '/bootstrap/app.php';
    $app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
    Illuminate\Support\Facades\Http::preventStrayRequests();
    config(['media.owner_bytes' => (int) $argv[4], 'media.global_bytes' => (int) $argv[5]]);
    $db = $app->make('db')->connection();
    $session = $db->selectOne('SELECT pg_backend_pid() AS id', [], false);
    file_put_contents($argv[1], (string) $session->id);
    $photo = new App\Modules\Media\Domain\CleanPhoto('12345', 'image/jpeg', 1, 1);
    $app->make(App\Modules\Media\Application\MediaStore::class)->upload($argv[2], $argv[3], 'fish', str_repeat('a', 64), str_repeat('b', 64), $photo, $photo);
    echo 'admitted';
    exit(1);
} catch (App\Shared\Exceptions\ApiException $e) {
    echo $e->errorCode;
    exit($e->errorCode === 'media_storage_quota_exceeded' ? 0 : 1);
} catch (Throwable $e) {
    echo $e::class;
    exit(1);
}
