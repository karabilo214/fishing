<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use Illuminate\Support\Facades\DB;
use Laravel\Pennant\Feature;

it('stores feature flags per user in the feature_flags table', function (): void {
    Feature::define('test-flag', fn(string $userId): bool => false);

    $user = User::factory()->create();

    expect(Feature::for($user->id)->active('test-flag'))->toBeFalse();

    Feature::for($user->id)->activate('test-flag');

    expect(Feature::for($user->id)->active('test-flag'))->toBeTrue()
        ->and(DB::table('feature_flags')->where('name', 'test-flag')->count())->toBe(1);
});
