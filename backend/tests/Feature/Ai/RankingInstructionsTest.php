<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Instructions\RankingInstructions;
use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;

it('pins the complete ranking candidate and exports only that instruction', function (): void {
    $bundle = app(RankingInstructions::class);
    $text = $bundle->read();
    expect($text->task)->toBe(AiTaskType::WaterbodyAnalysis)->and($text->version)->toBe(RankingInstructions::VERSION)
        ->and(hash('sha256', $text->body))->toBe(RankingInstructions::SHA256);
    expect(Artisan::call('ai:instructions:export', ['--ranking' => true]))->toBe(0);
    $manifest = json_decode(Artisan::output(), true, flags: JSON_THROW_ON_ERROR);
    expect($manifest['models'])->toBe([])->and($manifest['tasks'])->toBe([])->and($manifest['instructions'])->toHaveCount(1)
        ->and($manifest['instructions'][0]['body'])->toBe($text->body);
    expect(Artisan::call('ai:instructions:show', ['task' => 'WATERBODY_ANALYSIS', '--ranking' => true]))->toBe(0);
    expect(rtrim(Artisan::output(), "\n"))->toBe(rtrim($text->body, "\n"));
    $this->artisan('ai:instructions:show', ['task' => 'DAILY_RECOMMENDATION', '--ranking' => true])->assertFailed();
    Http::assertNothingSent();
});

it('imports the immutable ranking instruction idempotently without routes or models', function (): void {
    $this->artisan('ai:instructions:import', ['--ranking' => true])->assertSuccessful();
    $this->artisan('ai:instructions:import', ['--ranking' => true])->assertSuccessful();
    expect(DB::table('ai_instruction_versions')->count())->toBe(1)->and(DB::table('ai_models')->count())->toBe(0)
        ->and(DB::table('ai_task_versions')->count())->toBe(0)->and(config('recommendation.ranking_enabled'))->toBeFalse();
    Http::assertNothingSent();
});

it('rejects a modified or absent ranking source before registry import', function (): void {
    $file = tempnam(sys_get_temp_dir(), 'ranking-instruction-');
    try {
        file_put_contents($file, 'Modified candidate body.');
        expect(fn() => (new RankingInstructions($file))->read())->toThrow(AiConfigurationUnavailable::class);
        unlink($file);
        expect(fn() => (new RankingInstructions($file))->read())->toThrow(AiConfigurationUnavailable::class);
    } finally {
        if (is_file($file)) {
            unlink($file);
        }
    }
});
