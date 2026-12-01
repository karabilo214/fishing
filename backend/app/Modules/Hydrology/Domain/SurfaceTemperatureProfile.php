<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Domain;

use UnexpectedValueException;

/** Immutable, versioned learned parameters and honestly reported validation. */
final readonly class SurfaceTemperatureProfile
{
    public function __construct(
        public string $version,
        public float $depthM,
        public float $exchangeCoefficient,
        public float $biasCorrectionK,
        public float $empiricalRadiusK,
        public float $maeK,
        public float $testCoverage,
        public int $testLakes,
        public int $testDays,
        public float $energyWeight,
        public float $airMemoryDays,
    ) {}

    public static function fromJson(string $raw): self
    {
        $data = json_decode($raw, true, 32, JSON_THROW_ON_ERROR);
        if (! is_array($data) || ($data['schema'] ?? null) !== 'surface-temperature-profile/v1'
            || ($data['experimental'] ?? null) !== true || ! is_array($data['parameters'] ?? null)
            || ! is_array($data['validation'] ?? null)) {
            throw new UnexpectedValueException('Unsupported water temperature profile.');
        }
        $p = $data['parameters'];
        $v = $data['validation'];
        $depth = self::number($p['mixed_depth_m'] ?? null, 0.25, 30);
        $exchange = self::number($p['exchange_coefficient'] ?? null, 0.0001, 0.01);
        if (self::number($p['albedo'] ?? null, 0, 1) !== 0.07
            || self::number($p['emissivity'] ?? null, 0, 1) !== 0.97
            || ($v['mode'] ?? null) !== 'rolling-30d-cold-start-7d-fao56/v2') {
            throw new UnexpectedValueException('Unsupported water temperature runtime.');
        }

        return new self(
            SurfaceTemperatureModel::VERSION . ':' . hash('sha256', $raw),
            $depth,
            $exchange,
            self::number($data['bias_correction_k'] ?? null, -20, 20),
            self::number($v['empirical_radius_k'] ?? null, 0, 40),
            self::number($v['mae_k'] ?? null, 0, 40),
            self::number($v['observed_interval_coverage'] ?? null, 0, 1),
            (int) self::number($v['test_lakes'] ?? null, 1, 100000),
            (int) self::number($v['test_rows'] ?? null, 1, 100000000),
            self::number($v['energy_branch_weight'] ?? null, 0, 1),
            self::number($v['air_memory_days'] ?? null, 1, 28),
        );
    }

    private static function number(mixed $raw, float $lower, float $upper): float
    {
        if ((! is_int($raw) && ! is_float($raw)) || ! is_finite((float) $raw) || $raw < $lower || $raw > $upper) {
            throw new UnexpectedValueException('Invalid water temperature profile number.');
        }

        return (float) $raw;
    }
}
