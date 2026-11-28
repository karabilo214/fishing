<?php

declare(strict_types=1);

use App\Modules\User\Domain\Models\User;
use Illuminate\Support\Facades\DB;
use Laravel\Pennant\Feature;

it('stores feature flags per user in the feature_flags table', function (): void {
    Feature::define('test-flag', fn(User $user): bool => false);

    $user = User::factory()->create();

    expect(Feature::for($user)->active('test-flag'))->toBeFalse();

    Feature::for($user)->activate('test-flag');

    expect(Feature::for($user)->active('test-flag'))->toBeTrue()
        ->and(DB::table('feature_flags')->where('name', 'test-flag')->count())->toBe(1);
});
