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
    $db = $app->make('db')->connection();
    file_put_contents($argv[1], (string) $db->selectOne('SELECT pg_backend_pid() AS id', [], false)->id);
    $store = $app->make(App\Modules\Tackle\Application\TackleStore::class);
    if ($argv[2] === 'attach') {
        $store->create($argv[3], $argv[4], ['name' => 'Concurrent gear', 'category' => 'other', 'photo_ids' => [$argv[5]]]);
        echo 'attached';
    } else {
        echo json_encode($store->delete($argv[3], $argv[4], (int) $argv[6], true), JSON_THROW_ON_ERROR);
    }
} catch (Illuminate\Validation\ValidationException) {
    echo 'rejected';
} catch (Throwable $e) {
    echo $e::class;
    exit(1);
}
