<?php

declare(strict_types=1);

if (getenv('APP_ENV') !== 'testing' || getenv('DB_DATABASE') !== 'fishing_testing') {
    exit(2);
}
try {
    require dirname(__DIR__, 2) . '/vendor/autoload.php';
    $app = require dirname(__DIR__, 2) . '/bootstrap/app.php';
    $app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
    Illuminate\Support\Facades\Http::preventStrayRequests();
    config(['ai.budget' => Tests\Support\AiGatewayFixture::budget(), 'ai.budget.daily' => '10',
        'ai.budget.monthly' => '10', 'ai.budget.estimates.gateway-primary' => ['version' => 'before-lock/v1', 'ceiling' => '1']]);
    $db = $app->make('db')->connection();
    $session = $db->selectOne('SELECT pg_backend_pid() AS id', [], false);
    file_put_contents($argv[1], (string) $session->id);
    $configuration = $app->make(App\Shared\Contracts\Ai\AiTaskRegistry::class)->resolve(App\Shared\Contracts\Ai\AiTaskType::SessionSummary, 'primary/v1');
    $id = $app->make(App\Modules\Ai\Application\Budgets\SpendingBudget::class)->reserve($configuration);
    $row = $db->table('ai_budget_reservations')->where('id', $id)->first();
    echo json_encode(['state' => 'reserved', 'ceiling' => $row->ceiling, 'estimate_version' => $row->estimate_version], JSON_THROW_ON_ERROR);
} catch (App\Shared\Contracts\Ai\AiBudgetUnavailable) {
    echo json_encode(['state' => 'limited'], JSON_THROW_ON_ERROR);
} catch (Throwable $error) {
    echo 'unexpected:' . $error::class;
    exit(1);
}
