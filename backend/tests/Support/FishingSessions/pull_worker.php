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
    file_put_contents($argv[4], (string) $db->selectOne('SELECT pg_backend_pid() AS id', [], false)->id);
    $db->transaction(function () use ($app, $argv): void {
        $history = $app->make(App\Modules\FishingSessions\Application\FishingHistory::class);
        $current = $history->get($argv[1], 'fishing_session', $argv[2]);
        $session = ['session' => $current['session'], 'completion_evidence' => $current['completion_evidence']];
        $session['session']['ended_at'] = '2026-12-03T11:00:00Z';
        $completed = $history->apply($argv[1], 'fishing_session', $argv[2], $current['version'], $session);
        if ($completed->status !== App\Shared\Contracts\Sync\SyncStatus::Applied) {
            throw new RuntimeException('Synthetic completion failed.');
        }
        $event = json_decode(file_get_contents($app->basePath('tests/Fixtures/fishing-sync-v1.json')), true, flags: JSON_THROW_ON_ERROR)['event'];
        $event['event']['owner_id'] = $argv[1];
        $event['event']['session_id'] = $argv[2];
        $event['event']['id'] = $argv[3];
        if ($event['catch_details'] !== null) {
            $event['catch_details']['owner_id'] = $argv[1];
            $event['catch_details']['session_id'] = $argv[2];
            $event['catch_details']['event_id'] = $argv[3];
        }
        $saved = $history->apply($argv[1], 'fishing_event', $argv[3], null, $event);
        if ($saved->status !== App\Shared\Contracts\Sync\SyncStatus::Applied) {
            throw new RuntimeException('Synthetic event failed.');
        }
    });
    file_put_contents($argv[5], 'committed');
    echo 'committed';
} catch (Throwable $e) {
    // Metadata and failure class only; never print database connection values or payloads.
    echo $e::class;
    exit(1);
}
