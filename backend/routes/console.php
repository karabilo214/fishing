<?php

declare(strict_types=1);

use App\Modules\Weather\Application\WeatherSamples;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schedule;

// Idempotency marks are only needed while an event can still be retried.
Schedule::call(static function (): void {
    DB::table('processed_events')->where('processed_at', '<', now('UTC')->subDays(30))->delete();
})->name('prune-processed-events')->daily()->onOneServer();

// Finished operations are only needed while the app may still poll for them.
Schedule::call(static function (): void {
    DB::table('operations')->where('finished_at', '<', now('UTC')->subDays(30))->delete();
})->name('prune-operations')->daily()->onOneServer();

// Push results are kept long enough for any device to re-send a queued operation.
Schedule::call(static function (): void {
    DB::table('sync_operations')->where('created_at', '<', now('UTC')->subDays(30))->delete();
})->name('prune-sync-operations')->daily()->onOneServer();

// Original weather provider values are kept for a month (spec §4, WeatherSamples).
Schedule::call(static function (): void {
    app(WeatherSamples::class)->prune(now('UTC')->toDateTimeImmutable());
})->name('prune-weather-samples')->daily()->onOneServer();

// Official weather warnings: each feed is re-read (If-Modified-Since) every 10 minutes.
Schedule::command('weather-alerts:refresh')->name('refresh-weather-alerts')->everyTenMinutes()->withoutOverlapping()->onOneServer();
