<?php

declare(strict_types=1);

namespace App\Modules\Provider\Http\Controllers;

use App\Modules\Provider\Application\Basemaps;
use App\Modules\Provider\Http\Resources\BasemapResource;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;

final readonly class BasemapController
{
    public function __construct(private Basemaps $basemaps) {}

    /**
     * Base map styles, best first; the app falls back down the list. Available without an account.
     */
    public function index(): AnonymousResourceCollection
    {
        return BasemapResource::collection($this->basemaps->list());
    }
}
