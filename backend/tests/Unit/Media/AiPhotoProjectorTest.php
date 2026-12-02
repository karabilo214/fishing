<?php

declare(strict_types=1);

namespace Tests\Unit\Media;

use App\Modules\Media\Application\AiPhotoProjector;
use App\Shared\Contracts\Media\AiPhotoProjection;
use LogicException;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;
use Symfony\Component\Process\Process;

final class AiPhotoProjectorTest extends TestCase
{
    /** @return array<string,array{int,int,int,int}> */
    public static function shapes(): array
    {
        return ['landscape' => [2048, 512, 1024, 256], 'portrait' => [512, 2048, 256, 1024], 'small unchanged' => [17, 9, 17, 9]];
    }

    #[DataProvider('shapes')]
    public function test_aspect_ratio_no_upscale_and_deterministic_digest(int $width, int $height, int $outWidth, int $outHeight): void
    {
        $image = imagecreatetruecolor($width, $height);
        ob_start();
        imagejpeg($image, null, 100);
        $bytes = (string) ob_get_clean();
        unset($image);
        $projector = new AiPhotoProjector();
        $first = $projector->render($bytes, 'image/jpeg', hash('sha256', $bytes), $width, $height);
        $second = $projector->render($bytes, 'image/jpeg', hash('sha256', $bytes), $width, $height);
        self::assertSame([$outWidth, $outHeight], [$first->width, $first->height]);
        self::assertSame($first->bytes, $second->bytes);
        self::assertSame(hash('sha256', $bytes), $first->sourceSha256);
        self::assertSame(hash('sha256', $first->bytes), $first->sha256);
        self::assertSame(AiPhotoProjection::REVISION, $first->revision);
    }

    public function test_fresh_jpeg_encoding_removes_embedded_metadata(): void
    {
        $image = imagecreatetruecolor(20, 10);
        ob_start();
        imagejpeg($image);
        $bytes = (string) ob_get_clean();
        $payload = "Exif\0\0PRIVATE_GPS_CANARY";
        $bytes = substr($bytes, 0, 2) . "\xff\xe1" . pack('n', strlen($payload) + 2) . $payload . substr($bytes, 2);
        $result = (new AiPhotoProjector())->render($bytes, 'image/jpeg', hash('sha256', $bytes), 20, 10);
        self::assertStringNotContainsString('PRIVATE_GPS_CANARY', $result->bytes);
        self::assertStringNotContainsString("\xff\xe1", $result->bytes);
        self::assertStringNotContainsString("\xff\xe2", $result->bytes);
    }

    public function test_webp_alpha_survives_resizing_without_a_black_opaque_background(): void
    {
        $image = imagecreatetruecolor(2048, 512);
        imagealphablending($image, false);
        imagesavealpha($image, true);
        imagefill($image, 0, 0, imagecolorallocatealpha($image, 0, 0, 0, 127));
        imagefilledrectangle($image, 900, 100, 1100, 400, imagecolorallocatealpha($image, 255, 0, 0, 0));
        ob_start();
        imagewebp($image, null, 100);
        $bytes = (string) ob_get_clean();
        unset($image);
        $result = (new AiPhotoProjector())->render($bytes, 'image/webp', hash('sha256', $bytes), 2048, 512);
        self::assertSame('image/webp', $result->mime);
        self::assertSame([1024, 256], [$result->width, $result->height]);
        $decoded = imagecreatefromstring($result->bytes);
        self::assertSame(127, (imagecolorat($decoded, 0, 0) >> 24) & 127);
        self::assertSame(0, (imagecolorat($decoded, 500, 100) >> 24) & 127);
    }

    public function test_legitimate_canonical_q100_source_larger_than_input_eight_mib_is_projected(): void
    {
        // Keep fixture generation independent of accumulated framework test memory.
        $process = new Process([PHP_BINARY, '-d', 'memory_limit=512M', __DIR__ . '/../../Support/Media/projection_memory_worker.php']);
        $process->setTimeout(30);
        $process->run();
        self::assertTrue($process->isSuccessful(), 'The bounded projection worker failed.');
        $result = json_decode($process->getOutput(), true, flags: JSON_THROW_ON_ERROR);
        self::assertLessThan(8388608, $result['input_bytes']);
        self::assertGreaterThan(8388608, $result['canonical_bytes']);
        self::assertSame(1024, $result['width']);
        self::assertLessThanOrEqual(1024, $result['height']);
        self::assertTrue($result['source_digest_matches']);
        self::assertLessThanOrEqual(AiPhotoProjector::MAX_OUTPUT_BYTES, $result['output_bytes']);
    }
    public function test_projection_cannot_accidentally_enter_json_or_generic_serialized_payloads(): void
    {
        $projection = new AiPhotoProjection(str_repeat('a', 64), str_repeat('b', 64), 'PRIVATE_BYTES_CANARY', 'image/jpeg', 1, 1);
        foreach ([static fn(): string => json_encode($projection, JSON_THROW_ON_ERROR), static fn(): string => serialize($projection)] as $encode) {
            try {
                $encode();
                self::fail('Private bytes were serialized.');
            } catch (LogicException $e) {
                self::assertStringNotContainsString('PRIVATE_BYTES_CANARY', $e->getMessage());
            }
        }
    }

}
