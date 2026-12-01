<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Biodiversity;

use App\Shared\Contracts\Providers\ImportedDatasetAccess;

/** Reviewed occurrence facts matched by dataset identity, never by a lake name alone. */
final readonly class LakeFishReports
{
    public function __construct(private ImportedDatasetAccess $access) {}

    /** @return list<array{scientific_name:string,evidence:list<array<string,mixed>>}> */
    public function find(string $source, string $record, string $country): array
    {
        if (! $this->access->allows('lake-fish-reports')) {
            return [];
        }
        /** @var array{records: list<array{waterbody_source:string,waterbody_record:string,country_code:string,scientific_name:string,evidence:array<string,mixed>}>} $data */
        $data = json_decode((string) file_get_contents(__DIR__ . '/../../Resources/fish_presence.json'), true, flags: JSON_THROW_ON_ERROR);
        $result = [];
        foreach ($data['records'] as $item) {
            if ($item['waterbody_source'] === $source && $item['waterbody_record'] === $record && $item['country_code'] === $country) {
                $result[] = ['scientific_name' => $item['scientific_name'], 'evidence' => [$item['evidence']]];
            }
        }

        return $result;
    }
}
