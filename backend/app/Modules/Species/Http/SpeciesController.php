<?php

declare(strict_types=1);

namespace App\Modules\Species\Http;

use App\Modules\Species\Application\CatalogueReader;
use App\Modules\Species\Http\Requests\SpeciesPageRequest;
use App\Modules\Species\Http\Requests\SpeciesVersionRequest;
use App\Modules\Species\Http\Resources\CatalogueResource;
use App\Modules\Species\Http\Resources\TaxonResource;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;

final readonly class SpeciesController
{
    public function __construct(private CatalogueReader $catalogue) {}
    /** Current public taxonomy/name-alias release. No presence, legality or measurement assertions. */
    public function catalog(SpeciesVersionRequest $request): CatalogueResource|\Illuminate\Http\JsonResponse
    {
        if ($request->string('schema_version')->toString() === 'v2') {
            return new \Illuminate\Http\JsonResponse(['data' => $this->catalogue->curatedMetadata($request->has('version') ? $request->string('version')->toString() : null)]);
        }
        return new CatalogueResource($this->catalogue->release());
    }
    /** A full snapshot page pinned to an immutable version; at most 500 records, UUID ascending. */
    public function index(SpeciesPageRequest $request): AnonymousResourceCollection|\Illuminate\Http\JsonResponse
    {
        if ($request->string('schema_version')->toString() === 'v2') {
            return new \Illuminate\Http\JsonResponse($this->catalogue->curatedPage($request->string('version')->toString(), $request->has('after') ? $request->string('after')->toString() : null));
        }
        $page = $this->catalogue->page($request->string('version')->toString(), $request->has('after') ? $request->string('after')->toString() : null);
        return TaxonResource::collection($page['data'])->additional(['meta' => ['version' => $page['version'],'content_sha256' => $page['version'],'count' => $page['count'],'next_after' => $page['next_after']]]);
    }
    public function show(SpeciesVersionRequest $request, string $species): TaxonResource|\Illuminate\Http\JsonResponse
    {
        if ($request->string('schema_version')->toString() === 'v2') {
            return new \Illuminate\Http\JsonResponse($this->catalogue->curatedTaxon($species, $request->has('version') ? $request->string('version')->toString() : null));
        }
        $this->catalogue->release($request->has('version') ? $request->string('version')->toString() : null);
        $taxon = $this->catalogue->find($species, $request->has('version') ? $request->string('version')->toString() : $this->catalogue->release()->version);
        if ($taxon === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        return (new TaxonResource($taxon))->additional(['meta' => ['version' => $taxon->catalogueVersion,'content_sha256' => $taxon->catalogueVersion]]);
    }
}
