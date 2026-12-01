<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Biodiversity;

use Illuminate\Http\Client\Factory;
use UnexpectedValueException;

/** Published georeferenced occurrences; never a census or inferred absence. */
final readonly class GbifFish
{
    public const string ID = 'gbif-occurrences';

    // Public Catalogue of Life dataset identifier, not an authentication credential.
    private const string COL_XR = '7ddf754f-d193-4cc9-b351-99906754a03b';

    public function __construct(private Factory $http) {}

    /** @return array{records: list<array<string, mixed>>, truncated: bool} */
    public function fetch(string $geometry, float $timeout): array
    {
        $records = [];
        $ended = false;
        for ($offset = 0; $offset < 1500; $offset += 300) {
            $response = $this->http->timeout($timeout)->acceptJson()->get('https://api.gbif.org/v1/occurrence/search', [
                // Pin COL XR: legacy numeric class keys no longer identify this group reliably.
                'checklistKey' => self::COL_XR, 'taxonKey' => '8VR36',
                'geometry' => $geometry, 'hasCoordinate' => 'true', 'hasGeospatialIssue' => 'false',
                'occurrenceStatus' => 'PRESENT', 'limit' => 300, 'offset' => $offset,
            ])->throw()->json();
            if (! is_array($response) || ! isset($response['results']) || ! is_array($response['results'])) {
                throw new UnexpectedValueException('Invalid GBIF occurrence response.');
            }
            foreach ($response['results'] as $record) {
                if (is_array($record)) {
                    /** @var array<string, mixed> $record */
                    $records[] = $record;
                }
            }
            if (($response['endOfRecords'] ?? false) === true) {
                $ended = true;
                break;
            }
        }

        return ['records' => $records, 'truncated' => ! $ended];
    }
}
