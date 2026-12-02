<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Http\Controllers;

use App\Modules\Tackle\Application\TackleStore;
use App\Modules\Tackle\Domain\TackleRecord;
use App\Modules\Tackle\Http\Requests\DeleteTackleRequest;
use App\Modules\Tackle\Http\Requests\ListTackleRequest;
use App\Modules\Tackle\Http\Requests\TackleRequest;
use App\Modules\Tackle\Http\Resources\TackleResource;
use App\Shared\Security\ActorKey;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;

final readonly class TackleController
{
    public function __construct(private TackleStore $store, private \App\Modules\Tackle\Application\TackleCatalogue $catalogue) {}

    public function categories(): JsonResponse
    {
        $catalogue = $this->catalogue->get();
        return new JsonResponse(['schema_version' => 'tackle-catalog/v1',
            /** @var list<array{id:string,labels:array{en:string,de:string,ru:string,uk:string}}> */
            'data' => $catalogue['data'],
            /** @var list<array{key:string,type:string,required:bool,unit?:string}> */
            'fields' => $catalogue['fields'],
        ]);
    }

    public function index(ListTackleRequest $request): AnonymousResourceCollection
    {
        /** @var array{after?:string,include_archived?:bool|string|int} $valid */
        $valid = $request->validated();
        $records = $this->store->listing(self::owner($request), $valid['after'] ?? null, (bool) ($valid['include_archived'] ?? false));
        return TackleResource::collection(array_map(static fn(array $r): TackleRecord => new TackleRecord($r), $records))->additional(['next_cursor' => count($records) === 50 ? $records[49]['id'] : null]);
    }
    public function show(Request $request, string $tackle): TackleResource
    {
        return new TackleResource(new TackleRecord($this->store->get(self::owner($request), $tackle)));
    }
    public function store(TackleRequest $request): JsonResponse
    {
        $input = $request->validated();
        $id = $input['id'];
        unset($input['id']);
        $result = $this->store->create(self::owner($request), is_string($id) ? strtolower($id) : '', $input);
        if ($result['created']) {
            return (new TackleResource(new TackleRecord($result['record'])))->response()->setStatusCode(201);
        }
        return (new TackleResource(new TackleRecord($result['record'])))->response();
    }
    public function update(TackleRequest $request, string $tackle): TackleResource
    {
        $input = $request->validated();
        /** @var int|string $rawVersion */
        $rawVersion = $input['base_version'];
        $version = (int) $rawVersion;
        unset($input['base_version']);
        return new TackleResource(new TackleRecord($this->store->update(self::owner($request), $tackle, $version, $input)));
    }
    public function destroy(DeleteTackleRequest $request, string $tackle): JsonResponse
    {
        /** @var array{base_version:int|string,delete_photos:bool|int|string,delete_photo_ids?:list<string>} $input */
        $input = $request->validated();
        return new JsonResponse([/** @var array{deleted:true,version:int,deleted_photo_ids:list<string>,retained_photo_ids:list<string>,pending_photo_ids:list<string>} */ 'data' => $this->store->delete(self::owner($request), $tackle, (int) $input['base_version'], (bool) $input['delete_photos'], isset($input['delete_photo_ids']) ? array_map(strtolower(...), $input['delete_photo_ids']) : null)]);
    }
    private static function owner(Request $request): string
    {
        $user = $request->user();
        return $user instanceof Authenticatable ? ActorKey::identifier($user) : throw new AuthenticationException();
    }
}
