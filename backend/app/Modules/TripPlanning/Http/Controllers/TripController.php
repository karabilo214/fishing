<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Http\Controllers;

use App\Modules\TripPlanning\Application\TripDrafts;
use App\Modules\TripPlanning\Application\TripPreview;
use App\Modules\TripPlanning\Http\Requests\TripDraftRequest;
use App\Modules\TripPlanning\Http\Resources\TripDraftResource;
use App\Modules\TripPlanning\Http\Resources\TripPreviewResource;
use App\Shared\Security\ActorKey;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;
use Illuminate\Http\Response;

final readonly class TripController
{
    public function __construct(private TripDrafts $drafts, private TripPreview $preview) {}

    /** Stateless objective preview, available to guests. No AI calls; the road estimate excludes traffic. */
    public function preview(TripDraftRequest $request): TripPreviewResource
    {
        return new TripPreviewResource($this->preview->preview($request->draft()));
    }

    /** Own saved trip inputs. Source snapshots are fetched independently. */
    public function index(Request $request): AnonymousResourceCollection
    {
        return TripDraftResource::collection($this->drafts->list(self::owner($request)));
    }

    /** Save a partial draft without calling external services. */
    public function store(TripDraftRequest $request): JsonResponse
    {
        return (new TripDraftResource($this->drafts->create(self::owner($request), $request->draft())))->response()->setStatusCode(201);
    }

    public function show(Request $request, string $trip): TripDraftResource
    {
        return new TripDraftResource($this->drafts->get(self::owner($request), $trip));
    }

    /** Replace the saved input with the provided partial draft. */
    public function update(TripDraftRequest $request, string $trip): TripDraftResource
    {
        return new TripDraftResource($this->drafts->update(self::owner($request), $trip, $request->draft()));
    }

    public function destroy(Request $request, string $trip): Response
    {
        $this->drafts->delete(self::owner($request), $trip);

        return new Response(status: 204);
    }

    private static function owner(Request $request): string
    {
        $user = $request->user();
        return $user instanceof Authenticatable ? ActorKey::identifier($user) : throw new AuthenticationException();
    }
}
