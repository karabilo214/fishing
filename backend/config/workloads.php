<?php

declare(strict_types=1);

return [
    'ai_pending_and_running_limit' => (int) env('AI_WORKLOAD_QUEUE_LIMIT', 2000),
    'depth_daily_actor_limit' => (int) env('DEPTH_DAILY_ACTOR_LIMIT', 24),
    'depth_daily_server_limit' => (int) env('DEPTH_DAILY_SERVER_LIMIT', 500),
    'oldest_pending_warning_seconds' => (int) env('WORKLOAD_PENDING_WARNING_SECONDS', 900),
];
