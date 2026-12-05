<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Controllers;

use App\Modules\Waterbody\Application\BathymetryObservationQueries;
use App\Modules\Waterbody\Application\DepthGrid;
use App\Modules\Waterbody\Application\DepthGridQueries;
use App\Modules\Waterbody\Application\DepthGridRequests;
use App\Modules\Waterbody\Application\DepthTileArea;
use App\Modules\Waterbody\Application\ModelDepthQueries;
use App\Modules\Waterbody\Application\WaterbodyImagesImporter;
use App\Modules\Waterbody\Application\WaterbodyQueries;
use App\Modules\Waterbody\Application\WaterbodyRoutes;
use App\Modules\Waterbody\Http\Requests\BathymetryObservationsRequest;
use App\Modules\Waterbody\Http\Requests\DepthTilesRequest;
use App\Modules\Waterbody\Http\Requests\ModelDepthRequest;
use App\Modules\Waterbody\Http\Requests\NearbyRequest;
use App\Modules\Waterbody\Http\Requests\RouteRequest;
use App\Modules\Waterbody\Http\Resources\BathymetryObservationsResource;
use App\Modules\Waterbody\Http\Resources\DepthGridRequestResource;
use App\Modules\Waterbody\Http\Resources\DepthGridResource;
use App\Modules\Waterbody\Http\Resources\DepthTilesResource;
use App\Modules\Waterbody\Http\Resources\ModelDepthResource;
use App\Modules\Waterbody\Http\Resources\WaterbodyDepthsResource;
use App\Modules\Waterbody\Http\Resources\WaterbodyResource;
use App\Modules\Waterbody\Http\Resources\WaterbodyRouteResource;
use App\Shared\Contracts\Providers\ImportedDatasetAccess;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use App\Shared\Security\ActorKey;
use Illuminate\Container\Attributes\Storage;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Contracts\Filesystem\Filesystem;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;
use Illuminate\Http\Response;
use Illuminate\Support\Str;

final readonly class WaterbodyController
{
    public function __construct(
        private WaterbodyQueries $queries,
        private WaterbodyRoutes $routes,
        #[Storage('media-public')]
        private Filesystem $media,
    ) {}

    /**
     * Waterbodies within a radius (default 10 km, at most 50 km), nearest shoreline first.
     * Available without an account.
     */
    public function nearby(NearbyRequest $request): AnonymousResourceCollection
    {
        $rows = $this->queries->nearby(
            $request->number('lat', 0.0),
            $request->number('lon', 0.0),
            $request->number('radius_m', 10_000.0),
            (int) $request->number('limit', 20.0),
        );

        return WaterbodyResource::collection($rows);
    }

    /**
     * One waterbody with a simplified outline (GeoJSON, ~10 m tolerance).
     */
    public function show(string $waterbody): WaterbodyResource
    {
        $row = Str::isUuid($waterbody) ? $this->queries->find($waterbody) : null;
        if ($row === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }

        return new WaterbodyResource($row);
    }

    /**
     * The picture of a waterbody (WebP). The URL in the waterbody's `image` carries a version,
     * so the file may be cached for a year. Its licence and author come with `image`.
     */
    public function image(string $waterbody, string $kind): Response
    {
        $path = Str::isUuid($waterbody) && in_array($kind, WaterbodyImagesImporter::KINDS, true)
            ? $this->queries->imagePath($waterbody, $kind)
            : null;
        if ($path === null || ! $this->media->exists($path)) {
            throw ApiException::of(ErrorCode::NotFound);
        }

        return new Response((string) $this->media->get($path), 200, [
            'Content-Type' => 'image/webp',
            'Cache-Control' => 'public, max-age=31536000, immutable',
        ]);
    }

    /**
     * Depths of a waterbody with the display mode (A/B/C) and data provenance.
     *
     * Mode A carries measured depth zones; B and C never carry zones, so no depth is
     * invented where nothing was measured (AC-003).
     */
    public function depths(string $waterbody): WaterbodyDepthsResource
    {
        $depths = Str::isUuid($waterbody) ? $this->queries->depths($waterbody) : null;
        if ($depths === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }

        return new WaterbodyDepthsResource($depths);
    }

    /**
     * Fused nearshore depth grid (ADR-0062): depth ranges per ~10 m cell from satellites,
     * measured maps and models, for the depth layer and on-device casting-square choice.
     * Sources are not given per cell. Available without an account.
     */
    public function depthGrid(string $waterbody, DepthGridQueries $grids, DepthGridRequests $requests): DepthGridResource
    {
        $grid = Str::isUuid($waterbody) ? $grids->grid($waterbody) : null;
        if ($grid === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        if ($grid->status === 'no_data') {
            $state = $requests->state($waterbody);
            $grid = new DepthGrid($waterbody, $state === 'done' ? 'unavailable' : $state);
        }

        return new DepthGridResource($grid);
    }

    /**
     * Queues the server-side computation of a waterbody's depth grid (idempotent).
     * Only the waterbody id is needed; nobody's position is sent or stored.
     */
    public function requestDepthGrid(Request $request, string $waterbody, DepthGridRequests $requests, ImportedDatasetAccess $access): JsonResponse
    {
        $status = match (true) {
            ! Str::isUuid($waterbody) => null,
            // A disabled provider must not start computations.
            ! $access->allows('fused-nearshore-v1') => $requests->exists($waterbody) ? 'provider_disabled' : null,
            default => $requests->request($waterbody, self::depthActor($request)),
        };
        if ($status === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }

        return (new DepthGridRequestResource($waterbody, $status))->response()->setStatusCode(202);
    }

    /** Fetches public tiles and queues missing cells without receiving a private position. */
    public function depthTiles(DepthTilesRequest $request, string $waterbody, DepthTileArea $area): DepthTilesResource
    {
        $result = Str::isUuid($waterbody) ? $area->get($waterbody, $request->tiles(), self::depthActor($request)) : null;
        if ($result === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }

        return new DepthTilesResource($waterbody, $result['tiles'], $result['fused'], $result['model']);
    }

    private static function depthActor(Request $request): string
    {
        $owner = $request->user('sanctum');
        if ($owner instanceof Authenticatable) {
            return 'user:' . ActorKey::identifier($owner);
        }
        $ip = $request->ip();
        $packed = $ip === null ? false : inet_pton($ip);
        if (is_string($packed) && strlen($packed) === 16 && substr($packed, 0, 12) === str_repeat("\0", 10) . "\xff\xff") {
            $packed = substr($packed, 12);
        }

        return is_string($packed) ? 'network:' . bin2hex(substr($packed, 0, 8)) : 'network:unknown';
    }

    /** Published NVE points/contours with cursor pagination; quarantined surveys are withheld. */
    public function depthObservations(BathymetryObservationsRequest $request, string $waterbody, BathymetryObservationQueries $observations): BathymetryObservationsResource
    {
        $after = $request->validated('after', '');
        $page = Str::isUuid($waterbody)
            ? $observations->page($waterbody, $request->integer('limit', 200), is_string($after) ? $after : '')
            : null;
        if ($page === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }

        return new BathymetryObservationsResource($page);
    }

    /** A published model cell for broad-area analysis; never a precise casting depth. */
    public function modelDepth(ModelDepthRequest $request, string $waterbody, ModelDepthQueries $models): ModelDepthResource
    {
        $sample = Str::isUuid($waterbody)
            ? $models->sample($waterbody, $request->float('lat'), $request->float('lon'))
            : null;
        if ($sample === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }

        return new ModelDepthResource($sample);
    }

    /**
     * Travel distance and time to the nearest shore point from an approximate start.
     *
     * Asks a paid provider through the registry (quota, fallback, journal without
     * coordinates); answers are cached per waterbody, start cell and mode.
     */
    public function route(RouteRequest $request, string $waterbody): WaterbodyRouteResource
    {
        $mode = $request->mode();
        $route = Str::isUuid($waterbody)
            ? $this->routes->route($waterbody, $request->number('lat'), $request->number('lon'), $mode, $request->optionalNumber('destination_lat'), $request->optionalNumber('destination_lon'))
            : null;
        if ($route === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }

        return new WaterbodyRouteResource(['waterbody_id' => $waterbody, 'mode' => $mode->value, ...$route]);
    }
}
