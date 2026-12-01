<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Domain;

use InvalidArgumentException;

/** Frozen, empirical river profile; stations are historical training, never live inputs. */
final readonly class RiverTemperatureProfile
{
    /**
     * @param array<string, mixed> $data
     * @param array{center: list<float>, scale: list<float>, coefficients: list<float>} $parameters
     * @param array{scope: string, mae_k: float, empirical_radius_k: float, empirical_range_test_coverage: float, test_days: float, target_test_days: float, test_river_groups: float, test_sites: float} $validation
     */
    private function __construct(public array $data, public string $version, public array $parameters, public array $validation) {}

    public static function fromJson(string $raw): self
    {
        $data = json_decode($raw, true, flags: JSON_THROW_ON_ERROR);
        if (! is_array($data) || ($data['schema'] ?? null) !== 'river-temperature-profile/v1'
            || ($data['experimental'] ?? null) !== true || ($data['delay_days'] ?? null) !== 3) {
            throw new InvalidArgumentException('Unsupported river temperature profile.');
        }
        $parameters = $data['parameters'] ?? null;
        $validation = $data['validation'] ?? null;
        if (! is_array($parameters) || ($parameters['features'] ?? null) !== RiverTemperatureModel::FEATURES
            || ! is_array($validation) || ! is_string($validation['scope'] ?? null)
            || ! is_array($data['external_syke_spot_validation'] ?? null)
            || ! is_array($data['selection_audit'] ?? null)) {
            throw new InvalidArgumentException('Invalid river profile metadata.');
        }
        $center = self::vector($parameters['center'] ?? null, 12);
        $scale = self::vector($parameters['scale'] ?? null, 12);
        $coefficients = self::vector($parameters['coefficients'] ?? null, 13);
        foreach ($scale as $value) {
            if ($value <= 0) {
                throw new InvalidArgumentException('Invalid river coefficient scale.');
            }
        }
        $metrics = [];
        foreach (['mae_k', 'empirical_radius_k', 'empirical_range_test_coverage', 'test_days', 'target_test_days', 'test_river_groups', 'test_sites'] as $field) {
            $value = $validation[$field] ?? null;
            if (! is_numeric($value) || ! is_finite((float) $value) || $value < 0
                || ($field === 'empirical_range_test_coverage' && $value > 1)) {
                throw new InvalidArgumentException('Invalid river validation.');
            }
            $metrics[$field] = (float) $value;
        }
        /** @var array<string, mixed> $data */
        return new self(
            $data,
            'river-weather-response/v1:' . substr(hash('sha256', $raw), 0, 16),
            ['center' => $center, 'scale' => $scale, 'coefficients' => $coefficients],
            ['scope' => $validation['scope'], ...$metrics],
        );
    }

    /** @return list<float> */
    private static function vector(mixed $values, int $count): array
    {
        if (! is_array($values) || ! array_is_list($values) || count($values) !== $count) {
            throw new InvalidArgumentException('Invalid river coefficients.');
        }
        $out = [];
        foreach ($values as $value) {
            if (! is_numeric($value) || ! is_finite((float) $value)) {
                throw new InvalidArgumentException('Invalid river coefficient.');
            }
            $out[] = (float) $value;
        }
        return $out;
    }
}
