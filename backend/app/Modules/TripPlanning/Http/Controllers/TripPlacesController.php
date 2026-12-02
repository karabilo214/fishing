<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Http\Controllers;

use App\Modules\TripPlanning\Domain\TripPlaceCandidates;
use App\Modules\TripPlanning\Http\Requests\TripPlaceResolveRequest;
use App\Modules\TripPlanning\Http\Requests\TripPlaceSearchRequest;
use App\Modules\TripPlanning\Http\Resources\TripPlacesResource;
use App\Shared\Contracts\TripPlanning\TripPlaces;

final readonly class TripPlacesController
{
    public function __construct(private TripPlaces $places) {}

    /** Explicit place search; no autocomplete. Search text stays in the private POST body. */
    public function search(TripPlaceSearchRequest $request): TripPlacesResource
    {
        return new TripPlacesResource(new TripPlaceCandidates($this->places->search($request->text(), $request->language())));
    }

    /** Resolve the selected map point without snapping it to the nearest postal address. */
    public function resolve(TripPlaceResolveRequest $request): TripPlacesResource
    {
        return new TripPlacesResource(new TripPlaceCandidates($this->places->resolve($request->point(), $request->language())));
    }
}
