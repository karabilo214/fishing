<?php

declare(strict_types=1);

namespace App\Modules\User\Domain\Models;

use App\Modules\User\Domain\Enums\DistanceUnit;
use App\Modules\User\Domain\Enums\LengthUnit;
use App\Modules\User\Domain\Enums\PressureUnit;
use App\Modules\User\Domain\Enums\SpeedUnit;
use App\Modules\User\Domain\Enums\TemperatureUnit;
use App\Modules\User\Domain\Enums\WeightUnit;
use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Model;

/**
 * Display preferences. The server always stores SI units; these only affect presentation (spec §30).
 * Defaults are metric for everyone (decision of 28.11.2026).
 *
 * @property string $user_id
 * @property LengthUnit $length_unit
 * @property DistanceUnit $distance_unit
 * @property WeightUnit $weight_unit
 * @property TemperatureUnit $temperature_unit
 * @property SpeedUnit $speed_unit
 * @property PressureUnit $pressure_unit
 * @property int $version
 * @property int $sync_seq
 */
#[Fillable(['user_id', 'length_unit', 'distance_unit', 'weight_unit', 'temperature_unit', 'speed_unit', 'pressure_unit'])]
final class Preferences extends Model
{
    public const array DEFAULTS = [
        'length_unit' => LengthUnit::Meter,
        'distance_unit' => DistanceUnit::Kilometer,
        'weight_unit' => WeightUnit::Kilogram,
        'temperature_unit' => TemperatureUnit::Celsius,
        'speed_unit' => SpeedUnit::MeterPerSecond,
        'pressure_unit' => PressureUnit::Hectopascal,
    ];

    public $incrementing = false;

    protected $table = 'user_preferences';

    protected $primaryKey = 'user_id';

    protected $keyType = 'string';

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return [
            'length_unit' => LengthUnit::class,
            'distance_unit' => DistanceUnit::class,
            'weight_unit' => WeightUnit::class,
            'temperature_unit' => TemperatureUnit::class,
            'speed_unit' => SpeedUnit::class,
            'pressure_unit' => PressureUnit::class,
        ];
    }
}
