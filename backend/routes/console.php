<?php

declare(strict_types=1);

use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schedule;

// Idempotency marks are only needed while an event can still be retried.
Schedule::call(static function (): void {
    DB::table('processed_events')->where('processed_at', '<', now('UTC')->subDays(30))->delete();
})->name('prune-processed-events')->daily()->onOneServer();
