<?php

declare(strict_types=1);

use App\Modules\Admin\Domain\Enums\AdminRole;
use Illuminate\Support\Facades\DB;

require_once __DIR__ . '/helpers.php';

it('shows providers with terms, coverage and recent use to a data manager', function (): void {
    DB::table('provider_usage')->insert([
        ['provider_id' => 'met-norway-locationforecast-2.0', 'day' => now('UTC')->toDateString(), 'requests' => 7, 'failures' => 1, 'skipped' => 0],
        ['provider_id' => 'met-norway-locationforecast-2.0', 'day' => now('UTC')->subDays(3)->toDateString(), 'requests' => 5, 'failures' => 0, 'skipped' => 2],
        ['provider_id' => 'met-norway-locationforecast-2.0', 'day' => now('UTC')->subDays(30)->toDateString(), 'requests' => 99, 'failures' => 9, 'skipped' => 9],
    ]);
    adminSignIn($this, makeAdmin([AdminRole::DataManager]));

    $providers = collect($this->getJson('/admin-api/v1/providers')->assertOk()->json('data'))->keyBy('id');

    $met = $providers['met-norway-locationforecast-2.0'];
    expect($met['kind'])->toBe('weather')
        ->and($met['licence'])->toBe('CC BY 4.0')
        ->and($met['commercial_use'])->toBeTrue()
        ->and($met['today'])->toBe(['requests' => 7, 'failures' => 1, 'skipped' => 0])
        ->and($met['week'])->toBe(['requests' => 12, 'failures' => 1, 'skipped' => 2])
        ->and($met['coverage'][0]['regional'])->toBeFalse()
        ->and($met['circuit_open'])->toBeFalse()
        ->and($providers['fmi-open-data-forecast']['coverage'][0]['regional'])->toBeTrue()
        ->and($providers['fmi-cap-warnings']['coverage'][0]['country_code'])->toBe('FI');
});

it('switches a provider off with a reason in the audit log', function (): void {
    adminSignIn($this, makeAdmin([AdminRole::DataManager]));

    $this->patchJson('/admin-api/v1/providers/fmi-open-data-forecast', ['enabled' => false])->assertStatus(422);
    $this->patchJson('/admin-api/v1/providers/fmi-open-data-forecast', ['enabled' => false, 'reason' => 'FMI outage notice'])
        ->assertOk()
        ->assertJsonPath('data.enabled', false);

    expect(DB::table('data_providers')->where('id', 'fmi-open-data-forecast')->value('enabled'))->toBeFalse();
    $audit = DB::table('audit_logs')->where('action', 'admin.provider.disabled')->first();
    expect($audit)->not->toBeNull()
        ->and($audit->subject_id)->toBe('fmi-open-data-forecast')
        ->and(json_decode((string) $audit->context, true)['reason'])->toBe('FMI outage notice');
    $this->patchJson('/admin-api/v1/providers/unknown', ['enabled' => true, 'reason' => 'test'])->assertNotFound();
});

it('lists imported data by section', function (): void {
    adminSignIn($this, makeAdmin([AdminRole::TechnicalAdministrator]));

    $sections = collect($this->getJson('/admin-api/v1/data')->assertOk()->json('data'))->keyBy('section');

    expect($sections->keys()->all())->toContain('waterbodies', 'names', 'bathymetry', 'images', 'weather_alerts', 'weather_samples')
        ->and($sections['waterbodies']['figures']['total'])->toBe(0)
        ->and($sections['images']['figures'])->toBe(['photos' => 0, 'satellite' => 0]);
});

it('keeps data screens from roles without the permission', function (): void {
    adminSignIn($this, makeAdmin([AdminRole::Support]));

    $this->getJson('/admin-api/v1/providers')->assertForbidden();
    $this->getJson('/admin-api/v1/data')->assertForbidden();
    $this->patchJson('/admin-api/v1/providers/fmi-open-data-forecast', ['enabled' => false, 'reason' => 'nope'])->assertForbidden();
});
