<?php

declare(strict_types=1);

if (getenv('APP_ENV') !== 'testing' || getenv('DB_DATABASE') !== 'fishing_testing') {
    exit(2);
}
try {
    require dirname(__DIR__, 2) . '/vendor/autoload.php';
    $app = require dirname(__DIR__, 2) . '/bootstrap/app.php';
    $app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
    [$script, $barrier, $ready] = $argv;
    config(['ai.budget' => Tests\Support\AiGatewayFixture::budget(), 'ai.budget.daily' => '1', 'ai.budget.monthly' => '1', 'ai.budget.estimates.gateway-primary.ceiling' => '1']);
    $session = $app->make('db')->connection()->selectOne('SELECT pg_backend_pid() AS id', [], false);
    file_put_contents($ready, (string) $session->id);
    $deadline = microtime(true) + 20;
    while (! is_file($barrier)) {
        if (microtime(true) > $deadline) {
            exit(3);
        }
        usleep(10000);
    }
    $configuration = $app->make(App\Shared\Contracts\Ai\AiTaskRegistry::class)->resolve(App\Shared\Contracts\Ai\AiTaskType::SessionSummary, 'primary/v1');
    $app->make(App\Modules\Ai\Application\Budgets\SpendingBudget::class)->reserve($configuration);
    echo 'reserved';
} catch (App\Shared\Contracts\Ai\AiBudgetUnavailable) {
    echo 'limited';
} catch (Throwable $error) {
    echo 'unexpected:' . $error::class;
    exit(1);
}
