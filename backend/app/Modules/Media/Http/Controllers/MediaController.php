<?php

declare(strict_types=1);

namespace App\Modules\Media\Http\Controllers;

use App\Modules\Media\Application\MediaStore;
use App\Modules\Media\Application\UploadPhotos;
use App\Modules\Media\Domain\MediaRecord;
use App\Modules\Media\Http\Requests\UploadMediaRequest;
use App\Modules\Media\Http\Resources\MediaResource;
use App\Shared\Security\ActorKey;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

final readonly class MediaController
{
    public function __construct(private MediaStore $store, private UploadPhotos $photos) {}

    /** Upload processed private variants. Whole-file retries use an immutable UUID and byte hashes. */
    public function upload(UploadMediaRequest $request): JsonResponse
    {
        /** @var array{id:string,purpose:string,processed_sha256:string,thumbnail_sha256:string,processed:\Illuminate\Http\UploadedFile,thumbnail:\Illuminate\Http\UploadedFile} $input */
        $input = $request->validated();
        $result = $this->photos->upload(self::owner($request), $input['id'], $input['purpose'], $input['processed_sha256'], $input['thumbnail_sha256'], $input['processed']->getContent(), $input['thumbnail']->getContent());
        if ($result['created']) {
            return (new MediaResource(new MediaRecord($result['record'])))->response()->setStatusCode(201);
        }
        return (new MediaResource(new MediaRecord($result['record'])))->response();
    }

    public function show(Request $request, string $media): MediaResource
    {
        return new MediaResource(new MediaRecord($this->store->get(self::owner($request), $media)));
    }

    public function index(Request $request): \Illuminate\Http\Resources\Json\AnonymousResourceCollection
    {
        /** @var array{after?:string|null} $valid */
        $valid = $request->validate(['after' => ['nullable', 'uuid']]);
        $records = $this->store->listing(self::owner($request), isset($valid['after']) ? (string) $valid['after'] : null);
        return MediaResource::collection(array_map(static fn(array $record): MediaRecord => new MediaRecord($record), $records))->additional(['next_cursor' => count($records) === 50 ? $records[49]['id'] : null]);
    }

    #[\Dedoc\Scramble\Attributes\Response(status: 200, mediaType: 'image/jpeg', type: 'string', format: 'binary')]
    #[\Dedoc\Scramble\Attributes\Response(status: 200, mediaType: 'image/webp', type: 'string', format: 'binary')]
    public function download(Request $request, string $media, string $variant): Response
    {
        $file = $this->store->download(self::owner($request), $media, $variant);
        return response($file['bytes'], 200, ['Content-Type' => $file['mime'], 'X-Content-Type-Options' => 'nosniff', 'Content-Disposition' => 'inline']);
    }

    public function destroy(Request $request, string $media): Response
    {
        /** @var array{base_version:string} $valid */
        $valid = $request->validate(['base_version' => ['required', 'string', 'regex:/^[1-9][0-9]{0,18}$/D']]);
        $this->store->delete(self::owner($request), $media, (string) $valid['base_version']);
        return response()->noContent();
    }
    private static function owner(Request $request): string
    {
        $user = $request->user();
        return $user instanceof \Illuminate\Contracts\Auth\Authenticatable ? ActorKey::identifier($user) : throw new \Illuminate\Auth\AuthenticationException();
    }

}
