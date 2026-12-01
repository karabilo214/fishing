<?php

declare(strict_types=1);

// A separate PDO session is essential: ordinary transaction-based tests cannot prove races.
if (getenv('APP_ENV') !== 'testing' || getenv('DB_DATABASE') !== 'fishing_testing') {
    exit(2);
}

try {
    require dirname(__DIR__, 2) . '/vendor/autoload.php';
    $app = require dirname(__DIR__, 2) . '/bootstrap/app.php';
    $app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
    [$script, $mode, $user, $operation, $barrier, $ready] = $argv;
    $session = $app->make('db')->connection()->selectOne('SELECT pg_backend_pid() AS id', [], false);
    file_put_contents($ready . '.tmp', (string) $session->id);
    rename($ready . '.tmp', $ready);
    $deadline = microtime(true) + 20;
    while (! is_file($barrier)) {
        if (microtime(true) > $deadline) {
            exit(3);
        }
        usleep(10000);
    }
    $quotas = $app->make(App\Shared\Contracts\Quota\Quotas::class);
    if ($mode === 'start') {
        $app->tag([Tests\Support\QuotaConcurrencyHandler::class], App\Shared\Contracts\Operations\OperationHandler::TAG);
        $result = $app->make(App\Shared\Contracts\Operations\Operations::class)->start($user, 'test.quota-start', [], $operation);
        echo $result->id;
    } elseif ($mode === 'reserve') {
        $quotas->reserve($user, $operation, new App\Shared\Contracts\Quota\QuotaCharge('test.race', 1));
        echo 'reserved';
    } else {
        $quotas->commit($user, $operation);
        echo 'committed';
    }
} catch (App\Shared\Exceptions\ApiException $error) {
    echo $error->errorCode;
} catch (Throwable $error) {
    echo 'unexpected:' . $error::class;
    exit(1);
}
