<?php

declare(strict_types=1);

namespace App\Modules\Species\Http\Resources;

use App\Shared\Contracts\Species\TaxonMetadata;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @mixin TaxonMetadata */
final class TaxonResource extends JsonResource
{
    /**
     * @return array{id:string,scientific_name:string,classification:array{kingdom:?string,phylum:?string,class:?string,order:?string,family:?string,genus:?string},aliases:list<array{language:string,name:string,source_ids:list<string>}>,extinct:?bool,extinction_status:string,source_conflicts:list<array{kind:string,status:string,source_ids:list<string>}>,source_records:list<array{id:string,source_id:string,provider:string,provider_version:string,taxonomic_status:string,accepted_name:?string,accepted_provider_id:?string,source_locator:string,asset_url:string,asset_sha256:string,fetched_at:string,source_review_status:string,license:?string,rights:string,rights_url:string,attribution:?string,doi:?string,dataset_title:?string,dataset_version:?string,rights_review:string,permission_status:?string,permission_reference:?string}>} */
    public function toArray(Request $request): array
    {
        /** @var TaxonMetadata $taxon */$taxon = $this->resource;
        /** @var array{id:string,scientific_name:string,classification:array{kingdom:?string,phylum:?string,class:?string,order:?string,family:?string,genus:?string},aliases:list<array{language:string,name:string,source_ids:list<string>}>,extinct:?bool,extinction_status:string,source_conflicts:list<array{kind:string,status:string,source_ids:list<string>}>,source_records:list<array{id:string,source_id:string,provider:string,provider_version:string,taxonomic_status:string,accepted_name:?string,accepted_provider_id:?string,source_locator:string,asset_url:string,asset_sha256:string,fetched_at:string,source_review_status:string,license:?string,rights:string,rights_url:string,attribution:?string,doi:?string,dataset_title:?string,dataset_version:?string,rights_review:string,permission_status:?string,permission_reference:?string}>} $data */$data = $taxon->data();
        return $data;
    }
}
