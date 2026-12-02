<?php

declare(strict_types=1);

namespace App\Modules\Media\Application;

use App\Shared\Contracts\Media\AiPhotoProjection;
use App\Shared\Contracts\Media\PrivateAiPhotos;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Contracts\Filesystem\Factory;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Support\Str;
use stdClass;
use Throwable;

final readonly class PrivateAiPhotoService implements PrivateAiPhotos
{
    public function __construct(private ConnectionInterface $db, private Factory $files, private AiPhotoProjector $projector) {}

    public function project(string $ownerId, string $mediaId, ?string $expectedSourceSha256 = null): AiPhotoProjection
    {
        if (! Str::isUuid($ownerId) || ! Str::isUuid($mediaId)) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        try {
            return $this->db->transaction(function () use ($ownerId, $mediaId, $expectedSourceSha256): AiPhotoProjection {
                if ($this->db->table('media_storage_control')->where('id', 1)->lockForUpdate()->first() === null) {
                    throw ApiException::of(ErrorCode::ServiceUnavailable);
                }
                $row = $this->db->table('media')->where('id', $mediaId)->where('user_id', $ownerId)->where('state', 'ready')->where('deleted', false)->lockForUpdate()->first();
                if ($row === null) {
                    throw ApiException::of(ErrorCode::NotFound);
                }
                /** @var (stdClass&object{sha256:string,mime_type:string,bytes:int,width:int,height:int})|null $variant */
                $variant = $this->db->table('media_variants')->where('media_id', $mediaId)->where('variant', 'processed')->first();
                if ($variant === null || $variant->bytes < 1 || $variant->bytes > AiPhotoProjector::MAX_SOURCE_BYTES) {
                    throw ApiException::of(ErrorCode::ServiceUnavailable);
                }
                if ($expectedSourceSha256 !== null && ! hash_equals($variant->sha256, $expectedSourceSha256)) {
                    throw ApiException::of(ErrorCode::Conflict);
                }
                $stream = $this->files->disk('media-private')->readStream(strtolower($mediaId) . '/processed');
                if (! is_resource($stream)) {
                    throw ApiException::of(ErrorCode::ServiceUnavailable);
                }
                try {
                    // Read at most the declared bounded size plus one byte, never an unbounded disk get.
                    $bytes = @stream_get_contents($stream, $variant->bytes + 1);
                } finally {
                    fclose($stream);
                }
                if ($bytes === false || strlen($bytes) !== $variant->bytes || ! hash_equals($variant->sha256, hash('sha256', $bytes))) {
                    throw ApiException::of(ErrorCode::ServiceUnavailable);
                }
                return $this->projector->render($bytes, $variant->mime_type, $variant->sha256, $variant->width, $variant->height);
            });
        } catch (ApiException $e) {
            throw $e;
        } catch (Throwable) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
    }
}
