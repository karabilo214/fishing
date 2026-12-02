<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\Models;

use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Model;

/**
 * @property string $operation_id
 * @property string $user_id
 * @property bool $generated
 * @property string $input_json
 */
#[Fillable(['operation_id', 'user_id', 'input_json', 'created_at'])]
final class DailyRecommendationInput extends Model
{
    protected $primaryKey = 'operation_id';
    protected $keyType = 'string';
    public $incrementing = false;
    public $timestamps = false;

    /** @return array<string, string> */
    protected function casts(): array
    {
        return ['input_json' => 'encrypted', 'generated' => 'boolean'];
    }
}
