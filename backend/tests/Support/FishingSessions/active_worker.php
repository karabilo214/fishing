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
    file_put_contents($argv[3], (string) $db->selectOne('SELECT pg_backend_pid() AS id', [], false)->id);
    $deadline = microtime(true) + 20;
    while (! is_file($argv[4])) {
        if (microtime(true) > $deadline) {
            exit(3);
        }
        usleep(10000);
    }
    $wire = json_decode(file_get_contents($app->basePath('tests/Fixtures/fishing-sync-v1.json')), true, flags: JSON_THROW_ON_ERROR)['session'];
    $wire['session']['id'] = $argv[2];
    $wire['session']['owner_id'] = $argv[1];
    $result = $app->make(App\Modules\FishingSessions\Application\FishingHistory::class)->apply($argv[1], 'fishing_session', $argv[2], null, $wire);
    echo $result->status->value;
} catch (Throwable $e) {
    echo $e::class;
    exit(1);
}
