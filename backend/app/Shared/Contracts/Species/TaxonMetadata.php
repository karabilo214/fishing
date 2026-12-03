<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Species;

final readonly class TaxonMetadata
{
    /**
     * @param array{kingdom:?string,phylum:?string,class:?string,order:?string,family:?string,genus:?string} $classification
     * @param list<array{language:string,name:string,source_ids:list<string>}> $aliases
     * @param list<array{kind:string,status:string,source_ids:list<string>}> $sourceConflicts
     * @param list<array<string,?string>> $sourceRecords
     */
    public function __construct(public string $id, public string $scientificName, public array $classification, public array $aliases, public ?bool $extinct, public string $extinctionStatus, public array $sourceConflicts, public array $sourceRecords, public string $catalogueVersion) {}

    /** @return array{id:string,scientific_name:string,classification:array{kingdom:?string,phylum:?string,class:?string,order:?string,family:?string,genus:?string},aliases:list<array{language:string,name:string,source_ids:list<string>}>,extinct:?bool,extinction_status:string,source_conflicts:list<array{kind:string,status:string,source_ids:list<string>}>,source_records:list<array<string,?string>>} */
    public function data(): array
    {
        return ['id' => $this->id,'scientific_name' => $this->scientificName,'classification' => $this->classification,'aliases' => $this->aliases,'extinct' => $this->extinct,'extinction_status' => $this->extinctionStatus,'source_conflicts' => $this->sourceConflicts,'source_records' => $this->sourceRecords];
    }
}
