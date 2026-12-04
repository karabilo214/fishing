<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Shared\Contracts\Providers\ImportedDatasetAccess;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Support\Str;
use InvalidArgumentException;
use JsonException;
use stdClass;
use UnexpectedValueException;

/** Explicit, bounded operator preparation; API reads never call this service. */
final readonly class ReliefBatch
{
    public const int DEFAULT_LIMIT = 25;
    public const int MAX_LIMIT = 100;

    public function __construct(private ConnectionInterface $db, private ImportedDatasetAccess $access, private ReliefSnapshots $snapshots) {}

    /** @return array<string,mixed> */
    public function run(string $dataset, int $limit = self::DEFAULT_LIMIT, ?string $after = null, bool $dryRun = false): array
    {
        if ($limit < 1 || $limit > self::MAX_LIMIT || ($after !== null && !Str::isUuid($after))) {
            throw new InvalidArgumentException('Invalid relief batch limit or cursor.');
        }
        $source = $this->db->table('bathymetry_datasets')->where('id', $dataset)->first();
        if ($source === null) {
            throw new ReliefSourceException('not_found', 'Unknown dataset.');
        }
        if ($source->mode !== 'A' || $source->kind !== 'measured_depth_zones') {
            throw new ReliefSourceException('unsupported_source', 'A measured depth-zone dataset is required.');
        }
        if (!$this->access->allows($dataset)) {
            throw new ReliefSourceException('provider_disabled', 'Dataset is unavailable in the provider registry.');
        }
        $after = $after === null ? null : strtolower($after);
        $query = $this->db->table('waterbody_depth_zones')->select('waterbody_id')->selectRaw('count(*) AS zone_count')
            ->where('dataset_id', $dataset)->whereNotNull('waterbody_id')->groupBy('waterbody_id')->orderBy('waterbody_id')->limit($limit + 1);
        if ($after !== null) {
            $query->where('waterbody_id', '>', $after);
        }
        $rows = $query->get();
        $more = $rows->count() > $limit;
        $records = [];
        $cursor = $after;
        $failed = 0;
        $stopped = false;
        foreach ($rows->take($limit) as $row) {
            /** @var stdClass&object{waterbody_id:string,zone_count:int} $row */
            $base = ['waterbody_id' => $row->waterbody_id, 'zone_count' => (int) $row->zone_count];
            if ($dryRun) {
                $records[] = [...$base, 'status' => 'planned', 'within_zone_budget' => $row->zone_count <= MeasuredRelief::MAX_ZONES];
                $cursor = $row->waterbody_id;
                continue;
            }
            try {
                $result = $this->snapshots->build($row->waterbody_id, $dataset);
                /** @var array<string,mixed> $artifact */
                $artifact = $result['artifact'];
                $records[] = [...$base, 'status' => 'current', 'artifact_status' => $artifact['status'],
                    'source_sha256' => $artifact['source_sha256'], 'revision' => $result['revision'], 'built_at' => $result['built_at']];
            } catch (ReliefSourceException $error) {
                $failed++;
                $records[] = [...$base, 'status' => 'failed', 'code' => $error->reason];
                // A revoked or replaced dataset must not trigger the remaining calculations.
                if (in_array($error->reason, ['provider_disabled', 'unsupported_source', 'not_found'], true)) {
                    $stopped = true;
                    break;
                }
            } catch (InvalidArgumentException|UnexpectedValueException|JsonException) {
                $failed++;
                $records[] = [...$base, 'status' => 'failed', 'code' => 'calculation_failed'];
            }
            $cursor = $row->waterbody_id;
        }
        return ['schema_version' => 'measured-relief-batch/v1', 'dataset_id' => $dataset, 'planned_source_sha256' => $source->file_sha256, 'dry_run' => $dryRun,
            'status' => $stopped ? 'stopped' : ($failed > 0 ? 'partial' : 'completed'), 'failed' => $failed,
            'records' => $records, 'next_after' => $cursor, 'has_more' => $more || $stopped];
    }
}
