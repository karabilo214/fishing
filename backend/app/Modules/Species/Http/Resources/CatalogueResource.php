<?php

declare(strict_types=1);

namespace App\Modules\Species\Http\Resources;

use App\Modules\Species\Application\CatalogueReader;
use App\Modules\Species\Domain\CatalogueRelease;
use Carbon\CarbonImmutable;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @mixin CatalogueRelease */
final class CatalogueResource extends JsonResource
{
    /**
     * @return array{schema_version:string,version:string,content_sha256:string,digest_algorithm:string,count:int,canonical_bytes:int,canonical_gzip_bytes:int,published_at:string,scope:string,page_limit:int,sources:list<array{id:string,provider:string,provider_version:string,license:?string,rights:string,rights_url:string,attribution:?string,doi:?string,dataset_title:?string,dataset_version:?string,rights_review:string,permission_status:?string,permission_reference:?string}>} */
    public function toArray(Request $request): array
    {
        /** @var CatalogueRelease $release */$release = $this->resource;
        /** @var list<array{id:string,provider:string,provider_version:string,license:?string,rights:string,rights_url:string,attribution:?string,doi:?string,dataset_title:?string,dataset_version:?string,rights_review:string,permission_status:?string,permission_reference:?string}> $sources */$sources = $release->sources;
        return ['schema_version' => 'species-catalog/v1','version' => (string) $release->version,'content_sha256' => (string) $release->version,'digest_algorithm' => 'sha256-canonical-json-lines/v1',
            'count' => (int) $release->count,'canonical_bytes' => (int) $release->canonicalBytes,'canonical_gzip_bytes' => (int) $release->canonicalGzipBytes,'published_at' => CarbonImmutable::parse((string) $release->publishedAt)->utc()->format(DATE_ATOM),'scope' => 'taxonomy_name_aliases_only','page_limit' => CatalogueReader::PAGE_LIMIT,'sources' => $sources];
    }
}
