<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Biology;

use Illuminate\Support\Facades\File;
use RuntimeException;

/** Admission of basin candidates, never a claim that a fish is absent locally. */
final class FishHabitatProfiles
{
    public const string SOURCE = 'fishbase-habitat-profiles';

    public const string POLICY = 'inland-habitat/v1';

    /** @var array<string, array<string, mixed>>|null */
    private ?array $profiles = null;

    public function exclusionReason(string $scientificName, string $waterbodyKind): ?string
    {
        $profile = $this->profiles()[$scientificName] ?? null;
        if ($profile === null || ($profile['freshwater'] ?? null) !== true) {
            return 'freshwater_habitat_unconfirmed';
        }
        $migrations = $profile['migration'] ?? [];
        foreach (is_array($migrations) ? $migrations : [] as $migration) {
            // Non-marine freshwater populations are not banned by a migration label.
            if (($profile['marine'] ?? null) !== false && is_string($migration) && in_array($migration, ['anadromous', 'catadromous', 'amphidromous', 'oceanodromous'], true)) {
                return 'local_population_confirmation_required';
            }
        }
        if ($waterbodyKind === 'river') {
            return ($profile['streams'] ?? null) === true ? null : 'river_habitat_unconfirmed';
        }
        if (! in_array($waterbodyKind, ['lake', 'reservoir', 'regulated_lake', 'pond'], true)) {
            return 'waterbody_habitat_unknown';
        }
        if (($profile['lakes'] ?? null) !== true) {
            return 'standing_water_habitat_unconfirmed';
        }


        return null;
    }

    /** @return array<string, bool> */
    public function summarize(string $scientificName): array
    {
        $profile = $this->profiles()[$scientificName] ?? [];

        return array_filter(
            array_intersect_key($profile, array_flip(['freshwater', 'lakes', 'streams'])),
            is_bool(...),
        );
    }

    /** @return array<string, array<string, mixed>> */
    private function profiles(): array
    {
        if ($this->profiles !== null) {
            return $this->profiles;
        }
        $data = json_decode(File::get(resource_path('data/fish_habitats.json')), true, flags: JSON_THROW_ON_ERROR);
        if (! is_array($data) || ($data['format'] ?? null) !== 'inland-fish-habitats/v1' || ! is_array($data['profiles'] ?? null)) {
            throw new RuntimeException('Unsupported fish habitat profiles.');
        }
        /** @var array<string, array<string, mixed>> $profiles */
        $profiles = $data['profiles'];

        return $this->profiles = $profiles;
    }
}
