<?php

declare(strict_types=1);

namespace App\Modules\Species\Application;

use App\Modules\Species\Domain\TaxonomyProjection;
use App\Modules\Species\Infrastructure\Import\TaxonomyDataset;
use App\Shared\Contracts\Audit\AuditTrail;
use App\Shared\Contracts\DataAdmin\ProviderAdministration;
use Illuminate\Database\ConnectionInterface;
use LogicException;

/** Explicit console approval for a completely published taxonomy slice, not provider-wide policy changes. */
final readonly class EnableCatalogue
{
    public function __construct(private ConnectionInterface $db, private ProviderAdministration $providers, private AuditTrail $audit) {}
    /** Returns true only for an actual disabled-to-enabled change. */
    public function enable(string $version): bool
    {
        if (preg_match('/^[a-f0-9]{64}$/D', $version) !== 1) {
            throw new LogicException('Invalid expected species version.');
        }
        return $this->db->transaction(function () use ($version): bool {
            $control = $this->db->table('species_catalogue_control')->where('id', 1)->lockForUpdate()->first();
            $release = $this->db->table('species_catalogue_releases')->where('version', $version)->where('sealed', true)->first();
            if ($control === null || $control->active_version !== $version || $release === null) {
                throw new LogicException('Expected sealed species release is not active.');
            }
            $hash = hash_init('sha256');
            $count = 0;
            foreach ($this->db->table('species_catalogue_entries')->where('version', $version)->orderBy('id')->cursor() as $row) {
                hash_update($hash, TaxonomyProjection::text($row->canonical_json) . "\n");
                $count++;
            }
            if ($count < 1 || $count !== $release->count || !hash_equals($version, hash_final($hash))) {
                throw new LogicException('Species release is incomplete.');
            }
            $registered = null;
            foreach ($this->providers->providers() as $provider) {
                if ($provider->id === TaxonomyDataset::ID) {
                    $registered = $provider;
                }
            }
            if ($registered === null || $registered->kind !== 'biodiversity' || !$registered->commercialUse || $registered->costModel !== 'free') {
                throw new LogicException('Expected taxonomy dataset registration is unavailable.');
            }
            if ($registered->enabled) {
                return false;
            }
            $enabled = $this->providers->setEnabled(TaxonomyDataset::ID, true);
            if ($enabled === null || !$enabled->enabled) {
                throw new LogicException('Taxonomy dataset activation failed.');
            }
            $this->audit->record('species.catalogue.enabled', 'data_provider', TaxonomyDataset::ID, ['channel' => 'console','version' => $version,'count' => $count]);
            return true;
        });
    }
}
