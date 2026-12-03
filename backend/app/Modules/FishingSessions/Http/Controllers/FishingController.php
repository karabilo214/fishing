<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Http\Controllers;

use App\Modules\FishingSessions\Application\FishingHistory;
use App\Modules\FishingSessions\Http\Requests\FishingWriteRequest;
use App\Modules\FishingSessions\Http\Requests\ResolveActiveRequest;
use App\Modules\FishingSessions\Http\Resources\FishingHistoryResource;
use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncResult;
use App\Shared\Contracts\Sync\SyncStatus;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use App\Shared\Security\ActorKey;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\ValidationException;

final readonly class FishingController
{
    public function __construct(private FishingHistory $history) {}

    public function sessions(Request $request): JsonResponse
    {
        return $this->listing($request, 'fishing_session');
    }

    public function active(Request $request): JsonResponse
    {
        return new JsonResponse([/** @var array<string,mixed>|null */ 'data' => $this->history->active(self::owner($request))]);
    }

    public function session(Request $request, string $session): FishingHistoryResource
    {
        return new FishingHistoryResource($this->history->get(self::owner($request), 'fishing_session', $session));
    }

    public function createSession(FishingWriteRequest $request): FishingHistoryResource
    {
        return $this->write($request, 'fishing_session');
    }

    public function updateSession(FishingWriteRequest $request, string $session): FishingHistoryResource
    {
        return $this->write($request, 'fishing_session', $session);
    }

    public function complete(FishingWriteRequest $request, string $session): FishingHistoryResource
    {
        $data = $request->validated('data');
        if (! is_array($data) || (is_array($data['session'] ?? null) ? ($data['session']['ended_at'] ?? null) : null) === null) {
            throw ValidationException::withMessages(['ended_at' => ['Completion requires an end instant.']]);
        }
        return $this->write($request, 'fishing_session', $session);
    }

    public function resolve(ResolveActiveRequest $request): JsonResponse
    {
        /** @var array<string,mixed> $input */
        $input = $request->rawInput();
        return new JsonResponse([/** @var array{records:list<array<string,mixed>>} */ 'data' => $this->history->resolve(self::owner($request), $input, $request->getContent())]);
    }

    public function events(Request $request, string $session): JsonResponse
    {
        return $this->listing($request, 'fishing_event', $session);
    }

    public function event(Request $request, string $session, string $event): FishingHistoryResource
    {
        $row = $this->history->get(self::owner($request), 'fishing_event', $event);
        if ($this->body($row, 'event')['session_id'] !== $session) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        return new FishingHistoryResource($row);
    }

    public function createEvent(FishingWriteRequest $request, string $session): FishingHistoryResource
    {
        return $this->write($request, 'fishing_event', parent: $session);
    }

    public function updateEvent(FishingWriteRequest $request, string $session, string $event): FishingHistoryResource
    {
        return $this->write($request, 'fishing_event', $event, parent: $session);
    }

    public function deleteEvent(FishingWriteRequest $request, string $session, string $event): FishingHistoryResource
    {
        return $this->write($request, 'fishing_event', $event, SyncAction::Delete, $session);
    }

    public function catch(Request $request, string $catch): FishingHistoryResource
    {
        $row = $this->history->get(self::owner($request), 'fishing_event', $catch);
        if ($this->body($row, 'event')['type'] !== 'catch') {
            throw ApiException::of(ErrorCode::NotFound);
        }
        return new FishingHistoryResource($row);
    }

    public function createCatch(FishingWriteRequest $request): FishingHistoryResource
    {
        return $this->write($request, 'fishing_event', catch: true);
    }

    public function updateCatch(FishingWriteRequest $request, string $catch): FishingHistoryResource
    {
        return $this->write($request, 'fishing_event', $catch, catch: true);
    }

    public function deleteCatch(FishingWriteRequest $request, string $catch): FishingHistoryResource
    {
        return $this->write($request, 'fishing_event', $catch, SyncAction::Delete, catch: true);
    }

    public function photos(Request $request, string $session): JsonResponse
    {
        return $this->listing($request, 'fishing_place_photo', $session);
    }

    public function createPhoto(FishingWriteRequest $request, string $session): FishingHistoryResource
    {
        return $this->write($request, 'fishing_place_photo', parent: $session);
    }

    public function updatePhoto(FishingWriteRequest $request, string $session, string $photo): FishingHistoryResource
    {
        return $this->write($request, 'fishing_place_photo', $photo, parent: $session);
    }

    public function deletePhoto(FishingWriteRequest $request, string $session, string $photo): FishingHistoryResource
    {
        return $this->write($request, 'fishing_place_photo', $photo, SyncAction::Delete, $session);
    }

    private function listing(Request $request, string $entity, ?string $session = null): JsonResponse
    {
        /** @var array{after?:string} $input */
        $input = $request->validate(['after' => ['sometimes', 'uuid']]);
        return new JsonResponse([/** @var list<array<string,mixed>> */ 'data' => $this->history->listing(self::owner($request), $entity, $input['after'] ?? null, $session)]);
    }

    private function write(FishingWriteRequest $request, string $entity, ?string $id = null, SyncAction $action = SyncAction::Upsert, ?string $parent = null, bool $catch = false): FishingHistoryResource
    {
        /** @var array{id?:string,base_version?:int|null,data:array<string,mixed>} $input */
        $input = $request->validated();
        $input['data'] = $request->rawData();
        $key = match ($entity) {
            'fishing_session' => 'session', 'fishing_event' => 'event', default => 'photo',
        };
        $id ??= $input['id'] ?? (is_string($this->body($input['data'], $key)['id'] ?? null) ? $this->body($input['data'], $key)['id'] : null);
        if ($id === null || isset($input['id']) && $input['id'] !== $id || $parent !== null && ($this->body($input['data'], $key)['session_id'] ?? null) !== $parent || $catch && ($this->body($input['data'], 'event')['type'] ?? null) !== 'catch') {
            throw ValidationException::withMessages(['id' => ['History identity does not match the route.']]);
        }
        $result = $this->history->apply(self::owner($request), $entity, $id, isset($input['base_version']) ? (int) $input['base_version'] : null, $input['data'], $action, $request->dataJson());
        return new FishingHistoryResource($this->accepted($result));
    }

    /** @return array<string,mixed> */
    private function accepted(SyncResult $result): array
    {
        if ($result->status === SyncStatus::Conflict) {
            throw ApiException::of(ErrorCode::Conflict, extensions: ['record' => $result->record, 'version' => $result->version, 'conflict_code' => $result->code]);
        }
        if ($result->status === SyncStatus::Rejected) {
            if ($result->code === 'validation_failed') {
                throw ValidationException::withMessages($result->errors);
            }
            throw new ApiException($result->code ?? 'conflict', $result->code === 'not_found' ? 404 : 409, 'Fishing history change rejected');
        }
        return $result->record ?? [];
    }

    /** @param array<string,mixed> $data
     * @return array<string,mixed>
     */
    private function body(array $data, string $key): array
    {
        $body = $data[$key] ?? null;
        if (! is_array($body)) {
            throw ValidationException::withMessages(['data' => ['A history envelope is required.']]);
        }
        /** @var array<string,mixed> $body */
        return $body;
    }

    private static function owner(Request $request): string
    {
        $user = $request->user();
        return $user instanceof Authenticatable ? ActorKey::identifier($user) : throw new AuthenticationException();
    }
}
