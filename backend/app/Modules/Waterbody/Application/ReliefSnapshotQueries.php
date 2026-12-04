<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use JsonException;
use UnexpectedValueException;

/** Public-source read path; never invokes topology or starts an operation. */
final readonly class ReliefSnapshotQueries
{
    public const int MAX_BYTES = 8 * 1024 * 1024;

    public function __construct(private ReliefSnapshots $snapshots) {}

    /** @return array<string,mixed> */
    public function read(string $waterbody, string $dataset, ?string $scope = null): array
    {
        $waterbody = strtolower($waterbody);
        try {
            return $this->snapshots->read($waterbody, $dataset, self::MAX_BYTES, $scope);
        } catch (ReliefSourceException $error) {
            if ($error->reason === 'not_found') {
                throw ApiException::of(ErrorCode::NotFound);
            }
            $status = $error->reason;
        } catch (UnexpectedValueException|JsonException) {
            $status = 'unavailable';
        }
        return ['schema_version' => $scope === null ? 'measured-relief-snapshot/v1' : 'measured-relief-snapshot/v2', 'waterbody_id' => $waterbody, 'dataset_id' => $dataset,
            'scope_key' => $scope ?? 'waterbody', 'scope' => null, 'available_scopes' => [],
            'status' => $status, 'built_at' => null, 'revision' => null, 'artifact' => null];
    }
}
