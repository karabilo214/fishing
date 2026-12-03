<?php

declare(strict_types=1);

namespace App\Modules\Admin\Http\Controllers;

use App\Modules\Admin\Http\Requests\CatalogueRequest;
use App\Shared\Contracts\CatalogueAdmin\CatalogueAdministration;
use Illuminate\Http\JsonResponse;

final readonly class CatalogueController
{
    public function __construct(private CatalogueAdministration $catalogues) {}
    public function metadata(): JsonResponse
    {
        /** @var array{data:array{languages:list<string>,source_version:?string,species_active_version:?string,categories_active_version:?string,category_ids:list<string>,length_types:list<string>,source_length_units:list<string>,source_mass_units:list<string>,page_limit:int}} $result */
        $result = $this->catalogues->metadata();
        return new JsonResponse($result);
    }
    public function species(CatalogueRequest $request): JsonResponse
    {
        /** @var array{data:list<array<string,mixed>>,meta:array{next_after:?string,limit:int,source_version:string,editorial_version:?string}} $result */
        $result = $this->catalogues->species($request->filters());
        return new JsonResponse($result);
    }
    public function speciesDetail(CatalogueRequest $request, string $species): JsonResponse
    {
        return new JsonResponse($this->catalogues->speciesDetail($species, $request->nullableText('source_version')));
    }
    public function drafts(CatalogueRequest $request): JsonResponse
    {
        /** @var array{data:list<array{id:string,kind:string,scope_id:?string,version:int,status:string,source_version:?string,base_active_version:?string,payload:array<string,mixed>,published_version:?string,created_at:string,updated_at:string}>,meta:array{next_after:?string,limit:int}} $result */
        $result = $this->catalogues->drafts($request->filters());
        return new JsonResponse($result);
    }
    public function draft(string $draft): JsonResponse
    {
        return new JsonResponse($this->catalogues->draft($draft));
    }
    public function categories(): JsonResponse
    {
        /** @var array{data:array{version:?string,categories:list<array{id:string,labels:array{en:string,de:string,ru:string,uk:string},position:int}>,fields:list<array<string,mixed>>}} $result */
        $result = $this->catalogues->categories();
        return new JsonResponse($result);
    }
    public function models(CatalogueRequest $request): JsonResponse
    {
        /** @var array{data:list<array{id:string,published_version:string,species_scientific_name:?string,payload:array<string,mixed>,normalized:array<string,string>,published_at:string,automatic_use:bool}>,meta:array{next_after:?string,limit:int}} $result */
        $result = $this->catalogues->models($request->filters());
        return new JsonResponse($result);
    }
    public function modelVersions(CatalogueRequest $request, string $model): JsonResponse
    {
        /** @var array{data:list<array{id:string,published_version:string,species_scientific_name:?string,payload:array<string,mixed>,normalized:array<string,string>,published_at:string,automatic_use:bool}>,meta:array{next_after:?string,limit:int}} $result */
        $result = $this->catalogues->models($request->filters(), $model);
        return new JsonResponse($result);
    }
    public function createSpecies(CatalogueRequest $request, string $species): JsonResponse
    {
        return new JsonResponse($this->catalogues->create('species', $species, $request->text('source_version'), $request->nullableText('base_active_version'), $request->payload(), $request->text('reason')), 201);
    }
    public function createCategories(CatalogueRequest $request): JsonResponse
    {
        return new JsonResponse($this->catalogues->create('tackle_categories', null, null, $request->nullableText('base_active_version'), $request->payload(), $request->text('reason')), 201);
    }
    public function createModel(CatalogueRequest $request): JsonResponse
    {
        return new JsonResponse($this->catalogues->create('measurement_model', null, null, $request->nullableText('base_active_version'), $request->payload(), $request->text('reason')), 201);
    }
    public function reviseModel(CatalogueRequest $request, string $model): JsonResponse
    {
        return new JsonResponse($this->catalogues->create('measurement_model', $model, null, $request->nullableText('base_active_version'), $request->payload(), $request->text('reason')), 201);
    }
    public function update(CatalogueRequest $request, string $draft): JsonResponse
    {
        return new JsonResponse($this->catalogues->update($draft, $request->baseVersion(), $request->payload(), $request->text('reason')));
    }
    public function publish(CatalogueRequest $request, string $draft): JsonResponse
    {
        return new JsonResponse($this->catalogues->publish($draft, $request->baseVersion(), $request->nullableText('base_active_version'), $request->text('reason')));
    }
}
