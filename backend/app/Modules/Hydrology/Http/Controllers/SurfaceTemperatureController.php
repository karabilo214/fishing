<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Http\Controllers;

use App\Modules\Hydrology\Application\SurfaceTemperatures;
use App\Modules\Hydrology\Http\Requests\SurfaceTemperatureRequest;
use App\Modules\Hydrology\Http\Resources\SurfaceTemperatureResource;
use Carbon\CarbonImmutable;

final readonly class SurfaceTemperatureController
{
    public function __construct(private SurfaceTemperatures $temperatures) {}

    /** Experimental daily surface water estimate, available to guests. Null means unavailable. */
    public function __invoke(SurfaceTemperatureRequest $request): SurfaceTemperatureResource
    {
        return new SurfaceTemperatureResource($this->temperatures->at(
            $request->point(),
            $request->kind(),
            CarbonImmutable::now()->toDateTimeImmutable(),
        ));
    }
}
