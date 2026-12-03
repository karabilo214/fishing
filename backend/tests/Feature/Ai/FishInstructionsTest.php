<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Instructions\FishInstructions;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;

it('shows exports and imports only the unique pinned typed fish candidate without choosing a model', function (): void {
    $fish = app(FishInstructions::class);
    $text = $fish->read();
    expect(strlen($text->body))->toBe(1009)->and(hash('sha256', $text->body))->toBe(FishInstructions::SHA256);
    $this->artisan('ai:instructions:show', ['task' => 'FISH_RECOGNITION','--fish' => true])->expectsOutputToContain('Identify ONE fish')->assertSuccessful();
    Artisan::call('ai:instructions:export', ['--fish' => true]);
    $manifest = json_decode(Artisan::output(), true, flags: JSON_THROW_ON_ERROR);
    expect($manifest['models'])->toBe([])->and($manifest['tasks'])->toBe([])->and($manifest['instructions'])->toHaveCount(1)->and($manifest['instructions'][0]['version'])->toBe(FishInstructions::VERSION)->and(hash('sha256', $manifest['instructions'][0]['body']))->toBe(FishInstructions::SHA256);
    $this->artisan('ai:instructions:import', ['--fish' => true])->assertSuccessful();
    $this->artisan('ai:instructions:import', ['--fish' => true])->assertSuccessful();
    expect(DB::table('ai_models')->count())->toBe(0)->and(DB::table('ai_task_versions')->count())->toBe(0);
    $row = DB::table('ai_instruction_versions')->where('task_type', 'FISH_RECOGNITION')->where('version', FishInstructions::VERSION)->sole();
    expect($row->sha256)->toBe(FishInstructions::SHA256)->and($row->body)->toBe($text->body);
    expect(config('fish_recognition.enabled'))->toBeFalse();
});

it('rejects mixed candidate flags and wrong task selections without instruction mutations', function (): void {
    $this->artisan('ai:instructions:show', ['task' => 'TACKLE_RECOGNITION','--fish' => true])->assertFailed();
    $this->artisan('ai:instructions:export', ['--fish' => true,'--ranking' => true])->assertFailed();
    $this->artisan('ai:instructions:import', ['--fish' => true,'--ranking' => true])->assertFailed();
    expect(DB::table('ai_instruction_versions')->count())->toBe(0);
});
