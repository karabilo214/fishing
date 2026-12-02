<?php

declare(strict_types=1);

namespace App\Modules\Media\Application;

use App\Modules\Media\Domain\CleanPhoto;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use finfo;
use Illuminate\Validation\ValidationException;
use SensitiveParameter;

/** Decode one bounded raster at a time; never pass source bytes or decoder errors to logs. */
final readonly class ProcessedPhoto
{
    public function clean(#[SensitiveParameter] string $bytes, string $variant): CleanPhoto
    {
        $thumb = $variant === 'thumbnail';
        $limit = $thumb ? 524288 : 8388608;
        $edge = $thumb ? 320 : 4096;
        $info = @getimagesizefromstring($bytes);
        $mime = (new finfo(FILEINFO_MIME_TYPE))->buffer($bytes);
        if (strlen($bytes) > $limit || $info === false || ! in_array($mime, ['image/jpeg', 'image/webp'], true)
            || $info['mime'] !== $mime || $info[0] < 1 || $info[1] < 1 || max($info[0], $info[1]) > $edge
            || $info[0] * $info[1] > ($thumb ? 102400 : ($mime === 'image/webp' ? 4194304 : 16000000))
            || ($mime === 'image/jpeg' && ! str_contains($bytes, "\xff\xd9"))
            || ($mime === 'image/webp' && $this->animatedWebp($bytes))) {
            throw ValidationException::withMessages([$variant => ['Invalid image. JPEG: at most 16000000 pixels; WebP: at most 4194304 pixels; processed edge 4096 and input 8388608 bytes; thumbnail edge 320 and input 524288 bytes.']]);
        }
        if (! extension_loaded('gd')) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
        $warning = false;
        set_error_handler(static function () use (&$warning): bool {
            $warning = true;
            return true;
        });
        try {
            $image = imagecreatefromstring($bytes);
        } finally {
            restore_error_handler();
        }
        if ($image === false || $warning) {
            throw ValidationException::withMessages([$variant => ['The image cannot be decoded.']]);
        }
        try {
            // Client preprocessing resolves EXIF orientation; refuse an unprocessed rotated JPEG.
            if ($mime === 'image/jpeg') {
                $stream = 'data://application/octet-stream;base64,' . base64_encode($bytes);
                $exif = @exif_read_data($stream);
                if (is_array($exif) && isset($exif['Orientation']) && $exif['Orientation'] !== 1) {
                    throw ValidationException::withMessages([$variant => ['Resolve image orientation before upload.']]);
                }
            }
            ob_start();
            try {
                $ok = $mime === 'image/jpeg' ? imagejpeg($image, null, 100) : imagewebp($image, null, 100);
                $clean = (string) ob_get_contents();
            } finally {
                ob_end_clean();
            }
            if (! $ok || $clean === '') {
                throw ApiException::of(ErrorCode::ServiceUnavailable);
            }
            return new CleanPhoto($clean, $mime, imagesx($image), imagesy($image));
        } finally {
            unset($image);
        }
    }

    private function animatedWebp(string $bytes): bool
    {
        // Parse RIFF chunks, not a substring that can also occur in compressed pixels.
        $riff = unpack('Vlength', substr($bytes, 4, 4));
        if (! is_array($riff) || $riff['length'] !== strlen($bytes) - 8) {
            return true;
        }
        for ($offset = 12, $size = strlen($bytes); $offset + 8 <= $size;) {
            $type = substr($bytes, $offset, 4);
            $length = unpack('Vlength', substr($bytes, $offset + 4, 4));
            $n = is_array($length) ? $length['length'] : $size;
            if (! is_int($n) || $n < 0 || $n > $size - $offset - 8 || in_array($type, ['ANIM', 'ANMF'], true)) {
                return true;
            }
            if ($type === 'VP8X' && $n >= 1 && (ord($bytes[$offset + 8]) & 2) !== 0) {
                return true;
            }
            $offset += 8 + $n + ($n % 2);
        }
        return $offset !== $size;
    }
}
