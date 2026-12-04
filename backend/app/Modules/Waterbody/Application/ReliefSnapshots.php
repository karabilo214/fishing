<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Modules\Waterbody\Domain\Relief\ReliefArtifact;
use Illuminate\Database\ConnectionInterface;
use JsonException;
use stdClass;
use UnexpectedValueException;

/** Currentness means matching calculation inputs, never that the historic survey is recent. */
final readonly class ReliefSnapshots
{
    public function __construct(private ConnectionInterface $db, private MeasuredReliefSource $sources, private MeasuredRelief $relief, private ReliefDelivery $delivery) {}

    /** @return array<string,mixed> */
    public function read(string $waterbody, string $dataset, ?int $maxBytes = null, ?string $scope = null): array
    {
        $waterbody = strtolower($waterbody);
        return $this->db->transaction(function () use ($waterbody, $dataset, $maxBytes, $scope): array {
            $source = $this->sources->lock($waterbody, $dataset, $scope);
            return $this->envelope($waterbody, $dataset, $source, $maxBytes);
        });
    }

    /** Explicit build only; read never computes topology on cache miss.
     * @return array<string,mixed>
     */
    public function build(string $waterbody, string $dataset, ?string $scope = null): array
    {
        $waterbody = strtolower($waterbody);
        return $this->db->transaction(function () use ($waterbody, $dataset, $scope): array {
            // Serialize builders, then acquire the shared source lock in the same order as read.
            $this->db->selectOne('SELECT pg_advisory_xact_lock(hashtextextended(?, 0))', ['measured-relief:' . $dataset . ':' . $waterbody . ($scope === null ? '' : ':' . $scope)]);
            $source = $this->sources->lock($waterbody, $dataset, $scope);
            try {
                $current = $this->envelope($waterbody, $dataset, $source);
            } catch (UnexpectedValueException|JsonException) {
                // An explicit build repairs the derived cache; read still rejects corrupt content.
                $current = ['status' => 'corrupt'];
            }
            if ($current['status'] === 'current') {
                $this->delivery->prepare($current);
                return $current;
            }
            $artifact = $this->relief->analyse($waterbody, $dataset, $scope);
            // A direct maintenance edit that bypasses the importer lock must not be cached as current.
            if ($this->sources->lock($waterbody, $dataset, $scope)->fingerprint !== $source->fingerprint) {
                throw new UnexpectedValueException('Relief source changed during calculation.');
            }
            $this->db->table('waterbody_relief_snapshots')->updateOrInsert(['waterbody_id' => $waterbody, 'dataset_id' => $dataset, 'scope_key' => $scope ?? 'waterbody'], [
                'input_fingerprint' => $source->fingerprint, 'revision' => $artifact['revision'],
                'artifact_json' => json_encode($artifact, JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION), 'built_at' => now(),
            ]);
            $result = $this->envelope($waterbody, $dataset, $source);
            $this->delivery->prepare($result);
            return $result;
        });
    }

    /** @return array<string,mixed> */
    private function envelope(string $waterbody, string $dataset, ReliefSource $source, ?int $maxBytes = null): array
    {

        /** @var array<string,mixed>|null $scope */
        $scope = $source->metadata['scope'] ?? null;
        $row = $this->db->table('waterbody_relief_snapshots')->where('waterbody_id', $waterbody)->where('dataset_id', $dataset)->where('scope_key', $scope['key'] ?? 'waterbody')->first();
        $base = ['schema_version' => $scope === null ? 'measured-relief-snapshot/v1' : 'measured-relief-snapshot/v2', 'waterbody_id' => $waterbody, 'dataset_id' => $dataset,
            'scope_key' => $scope['key'] ?? 'waterbody', 'scope' => $scope,
            'available_scopes' => $scope === null ? $this->sources->scopes($waterbody, $dataset) : []];
        if ($row === null) {
            return [...$base, 'status' => 'not_built', 'built_at' => null, 'revision' => null, 'artifact' => null];
        }
        /** @var stdClass&object{input_fingerprint:string,revision:string,artifact_json:string,built_at:string} $row */
        if (!hash_equals($source->fingerprint, $row->input_fingerprint)) {
            return [...$base, 'status' => 'stale', 'built_at' => $row->built_at, 'revision' => $row->revision, 'artifact' => null];
        }
        if ($maxBytes !== null && strlen($row->artifact_json) > $maxBytes) {
            return [...$base, 'status' => 'delivery_too_large', 'built_at' => $row->built_at, 'revision' => $row->revision, 'artifact' => null];
        }
        /** @var array<string,mixed> $artifact */
        $artifact = json_decode($row->artifact_json, true, flags: JSON_THROW_ON_ERROR);
        if (($artifact['schema_version'] ?? null) !== ($scope === null ? ReliefArtifact::VERSION : ReliefArtifact::SCOPED_VERSION) || ($artifact['waterbody_id'] ?? null) !== $waterbody
            || ($artifact['scope'] ?? null) !== $scope
            || ($artifact['dataset_id'] ?? null) !== $dataset || ($artifact['revision'] ?? null) !== $row->revision
            || !hash_equals($row->revision, ReliefArtifact::revision($artifact))) {
            throw new UnexpectedValueException('Stored relief integrity check failed.');
        }
        return [...$base, 'status' => 'current', 'built_at' => $row->built_at, 'revision' => $row->revision, 'artifact' => $artifact];
    }
}
