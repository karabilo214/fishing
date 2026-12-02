<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Http\Controllers;

use App\Modules\TripPlanning\Domain\TripRoadEstimate;
use App\Modules\TripPlanning\Http\Requests\TripRouteRequest;
use App\Modules\TripPlanning\Http\Resources\TripRoadResource;
use App\Shared\Contracts\TripPlanning\TripRoadRoutes;

final readonly class TripRouteController
{
    public function __construct(private TripRoadRoutes $routes) {}

    /** Road estimate and planning geometry from one source answer. No turn-by-turn or access permission guarantee. */
    public function __invoke(TripRouteRequest $request): TripRoadResource
    {
        return new TripRoadResource(new TripRoadEstimate($this->routes->estimate($request->point('origin'), $request->point('destination'))));
    }
}
