<?php

declare(strict_types=1);

namespace App\Modules\Media\Application;

use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Validation\ValidationException;
use SensitiveParameter;
use Throwable;

final readonly class UploadPhotos
{
    public function __construct(private MediaStore $store, private ProcessedPhoto $photos) {}

    /** @return array{record:array<string,mixed>,created:bool} */
    public function upload(string $owner, string $id, string $purpose, string $processedHash, string $thumbnailHash, #[SensitiveParameter] string $processedBytes, #[SensitiveParameter] string $thumbnailBytes): array
    {
        $images = [];
        foreach (['processed' => [$processedBytes, $processedHash], 'thumbnail' => [$thumbnailBytes, $thumbnailHash]] as $variant => [$bytes, $digest]) {
            try {
                if (! hash_equals($digest, hash('sha256', $bytes))) {
                    throw ApiException::of(ErrorCode::MediaChecksumMismatch);
                }
                $images[$variant] = $this->photos->clean($bytes, $variant);
            } catch (ValidationException|ApiException $e) {
                throw $e;
            } catch (Throwable) {
                throw ApiException::of(ErrorCode::ServiceUnavailable);
            }
        }
        /** @var array{processed:\App\Modules\Media\Domain\CleanPhoto,thumbnail:\App\Modules\Media\Domain\CleanPhoto} $images */
        return $this->store->upload($owner, $id, $purpose, $processedHash, $thumbnailHash, $images['processed'], $images['thumbnail']);
    }
}
