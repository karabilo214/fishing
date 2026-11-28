<?php

declare(strict_types=1);

namespace App\Modules\User\Domain\Models;

use App\Modules\User\Domain\Enums\Experience;
use App\Modules\User\Domain\Enums\FishingFrom;
use App\Modules\User\Domain\Enums\FishingMethod;
use Carbon\CarbonImmutable;
use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Casts\AsEnumCollection;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Collection;

/**
 * Personal profile. Everything except the public id is optional (spec §7).
 *
 * @property string $user_id
 * @property string $public_id
 * @property ?string $nickname
 * @property ?string $country_code ISO 3166-1 alpha-2
 * @property ?Experience $experience
 * @property ?FishingFrom $fishing_from
 * @property Collection<int, FishingMethod> $fishing_methods
 * @property int $version
 * @property int $sync_seq
 * @property CarbonImmutable $created_at
 * @property CarbonImmutable $updated_at
 */
#[Fillable(['user_id', 'public_id', 'nickname', 'country_code', 'experience', 'fishing_from', 'fishing_methods'])]
final class Profile extends Model
{
    public $incrementing = false;

    protected $table = 'user_profiles';

    protected $primaryKey = 'user_id';

    protected $keyType = 'string';

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return [
            'experience' => Experience::class,
            'fishing_from' => FishingFrom::class,
            'fishing_methods' => AsEnumCollection::of(FishingMethod::class),
        ];
    }
}
