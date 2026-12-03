<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Instructions\PlacePhotoInstructions;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;

it('registers the pinned photo instruction without models task routes or paid activation', function (): void {
    $candidate = app(PlacePhotoInstructions::class);
    $text = $candidate->read();
    expect(hash('sha256', $text->body))->toBe(PlacePhotoInstructions::SHA256);
    $this->artisan('ai:instructions:show', ['task' => 'PHOTO_ANALYSIS', '--place-photo' => true])
        ->expectsOutputToContain('Cells are not coordinates or metres.')->assertSuccessful();
    Artisan::call('ai:instructions:export', ['--place-photo' => true]);
    $manifest = json_decode(Artisan::output(), true, flags: JSON_THROW_ON_ERROR);
    expect($manifest['models'])->toBe([])->and($manifest['tasks'])->toBe([])
        ->and($manifest['instructions'])->toHaveCount(1)
        ->and($manifest['instructions'][0]['version'])->toBe(PlacePhotoInstructions::VERSION)
        ->and($manifest['instructions'][0]['body'])->toBe($text->body);
    $this->artisan('ai:instructions:import', ['--place-photo' => true])->assertSuccessful();
    $this->artisan('ai:instructions:import', ['--place-photo' => true])->assertSuccessful();
    $row = DB::table('ai_instruction_versions')->where('task_type', 'PHOTO_ANALYSIS')->where('version', PlacePhotoInstructions::VERSION)->sole();
    expect($row->sha256)->toBe(PlacePhotoInstructions::SHA256)->and($row->body)->toBe($text->body)
        ->and(DB::table('ai_models')->count())->toBe(0)->and(DB::table('ai_task_versions')->count())->toBe(0)
        ->and(config('photo_analysis.enabled'))->toBeFalse();
});

it('fails closed on mixed candidate selection wrong task or modified instruction bytes', function (): void {
    $this->artisan('ai:instructions:show', ['task' => 'FISH_RECOGNITION', '--place-photo' => true])->assertFailed();
    foreach (['--fish', '--ranking'] as $flag) {
        $this->artisan('ai:instructions:export', ['--place-photo' => true, $flag => true])->assertFailed();
        $this->artisan('ai:instructions:import', ['--place-photo' => true, $flag => true])->assertFailed();
    }
    $this->artisan('ai:instructions:show', ['task' => 'PHOTO_ANALYSIS', '--place-photo' => true, '--fish' => true])->assertFailed();
    expect(fn() => (new PlacePhotoInstructions(__FILE__))->read())->toThrow(App\Shared\Contracts\Ai\AiConfigurationUnavailable::class);
    expect(DB::table('ai_instruction_versions')->count())->toBe(0);
});
