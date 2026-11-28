<?php

declare(strict_types=1);

namespace App\Modules\User\Application;

use App\Modules\User\Domain\Models\Preferences;
use App\Modules\User\Domain\Models\Profile;

final readonly class ProfileData
{
    public function __construct(
        public Profile $profile,
        public Preferences $preferences,
        public string $locale,
    ) {}
}
