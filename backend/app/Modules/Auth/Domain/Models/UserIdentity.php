<?php

declare(strict_types=1);

namespace App\Modules\Auth\Domain\Models;

use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Concerns\HasUuids;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * External sign-in identity linked to an account (e.g. Google "sub").
 *
 * @property string $id
 * @property string $user_id
 * @property string $provider
 * @property string $provider_user_id
 * @property ?string $email
 * @property-read User $user
 */
#[Fillable(['provider', 'provider_user_id', 'email'])]
final class UserIdentity extends Model
{
    use HasUuids;

    public const string PROVIDER_GOOGLE = 'google';

    /**
     * @return BelongsTo<User, $this>
     */
    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }
}
