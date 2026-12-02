<?php

declare(strict_types=1);

namespace App\Modules\Media\Application;

use App\Shared\Contracts\Media\AiPhotoProjection;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use finfo;
use SensitiveParameter;
use Throwable;

/** Resource bounds, not nominal quality/size targets. Source bytes may grow after canonical q100 encoding. */
final readonly class AiPhotoProjector
{
    public const int MAX_SOURCE_BYTES = 104857600;
    public const int MAX_OUTPUT_BYTES = 8388608;
    public const int MAX_EDGE = 1024;

    public function render(#[SensitiveParameter] string $bytes, string $mime, string $sourceSha256, int $width, int $height): AiPhotoProjection
    {
        try {
            return $this->encode($bytes, $mime, $sourceSha256, $width, $height);
        } catch (Throwable) {
            // Decoder/encoder exceptions can contain source data. Never retain their cause.
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
    }

    private function encode(#[SensitiveParameter] string $bytes, string $mime, string $sourceSha256, int $width, int $height): AiPhotoProjection
    {
        $info = @getimagesizefromstring($bytes);
        if (! extension_loaded('gd') || strlen($bytes) > self::MAX_SOURCE_BYTES || ! hash_equals($sourceSha256, hash('sha256', $bytes))
            || ! in_array($mime, ['image/jpeg', 'image/webp'], true) || (new finfo(FILEINFO_MIME_TYPE))->buffer($bytes) !== $mime
            || $info === false || $info['mime'] !== $mime || $info[0] !== $width || $info[1] !== $height
            || min($width, $height) < 1 || max($width, $height) > 4096 || $width * $height > ($mime === 'image/jpeg' ? 16000000 : 4194304)
            || ($mime === 'image/jpeg' && ! str_contains($bytes, "\xff\xd9")) || ($mime === 'image/webp' && ! $this->singleWebp($bytes))) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
        $warning = false;
        set_error_handler(static function () use (&$warning): bool {
            $warning = true;
            return true;
        });
        try {
            $source = imagecreatefromstring($bytes);
        } finally {
            restore_error_handler();
        }
        if ($source === false || $warning) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
        $scale = min(1, self::MAX_EDGE / max($width, $height));
        $outWidth = max(1, (int) floor($width * $scale));
        $outHeight = max(1, (int) floor($height * $scale));
        $canvas = imagecreatetruecolor($outWidth, $outHeight);
        try {
            if ($mime === 'image/webp') {
                imagealphablending($canvas, false);
                imagesavealpha($canvas, true);
                $background = imagecolorallocatealpha($canvas, 0, 0, 0, 127);
                if ($background === false) {
                    throw ApiException::of(ErrorCode::ServiceUnavailable);
                }
                imagefill($canvas, 0, 0, $background);
            } else {
                $background = imagecolorallocate($canvas, 255, 255, 255);
                if ($background === false) {
                    throw ApiException::of(ErrorCode::ServiceUnavailable);
                }
                imagefill($canvas, 0, 0, $background);
            }
            imagecopyresampled($canvas, $source, 0, 0, 0, 0, $outWidth, $outHeight, $width, $height);
            ob_start();
            try {
                $ok = $mime === 'image/jpeg' ? imagejpeg($canvas, null, 90) : imagewebp($canvas, null, 90);
                $output = (string) ob_get_contents();
            } finally {
                ob_end_clean();
            }
            if (! $ok || $output === '' || strlen($output) > self::MAX_OUTPUT_BYTES) {
                throw ApiException::of(ErrorCode::ServiceUnavailable);
            }
            return new AiPhotoProjection($sourceSha256, hash('sha256', $output), $output, $mime, $outWidth, $outHeight);
        } finally {
            unset($canvas, $source);
        }
    }

    private function singleWebp(#[SensitiveParameter] string $bytes): bool
    {
        $size = strlen($bytes);
        $riff = unpack('Vlength', substr($bytes, 4, 4));
        if (! is_array($riff) || $riff['length'] !== $size - 8) {
            return false;
        }
        for ($offset = 12; $offset + 8 <= $size;) {
            $length = unpack('Vlength', substr($bytes, $offset + 4, 4));
            $n = is_array($length) ? $length['length'] : $size;
            $type = substr($bytes, $offset, 4);
            if (! is_int($n) || $n < 0 || $n > $size - $offset - 8 || in_array($type, ['ANIM', 'ANMF'], true)) {
                return false;
            }
            if ($type === 'VP8X' && $n > 0 && (ord($bytes[$offset + 8]) & 2) !== 0) {
                return false;
            }
            $offset += 8 + $n + ($n % 2);
        }
        return $offset === $size;
    }
}
