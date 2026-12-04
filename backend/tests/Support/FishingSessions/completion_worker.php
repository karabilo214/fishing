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
    $wire['session']['input']['waterbody_id'] = '90000000-0000-4000-8000-000000000001';
    $wire['session']['ended_at'] = $argv[5];
    $waterbody = '90000000-0000-4000-8000-000000000001';
    $digest = str_repeat('c', 64);
    $wire['completion_evidence'] = ['schema_version' => 'fishing-auto-completion/v1', 'origin' => 'auto_distance', 'owner_id' => $wire['session']['owner_id'], 'session_id' => $wire['session']['id'], 'version' => 2, 'run_id' => (string) Illuminate\Support\Str::uuid(), 'waterbody_id' => $waterbody, 'kind' => 'lake', 'basis' => 'mapped_source_contour', 'candidate_at' => '2026-12-03T10:10:00Z', 'observed_at' => $argv[5], 'received_at' => $argv[5], 'detected_at' => $argv[5], 'waiting_seconds' => 1800, 'revision' => hash('sha256', json_encode([$waterbody, 'lake', 'hydrolakes-v10', 'synthetic-source', $digest], JSON_UNESCAPED_SLASHES)), 'geometry_sha256' => $digest, 'source_id' => 'hydrolakes-v10', 'source_record' => 'synthetic-source', 'distance_m' => 1500, 'accuracy_m' => 10, 'threshold_m' => 1000];
    $result = $app->make(App\Modules\FishingSessions\Application\FishingHistory::class)->apply($argv[1], 'fishing_session', $argv[2], 1, $wire);
    echo json_encode(['status' => $result->status->value, 'ended_at' => $result->record['session']['ended_at'], 'completion_evidence' => $result->record['completion_evidence'], 'submitted' => $argv[5], 'submitted_evidence' => $wire['completion_evidence']], JSON_THROW_ON_ERROR);
} catch (Throwable $e) {
    echo $e::class;
    exit(1);
}
