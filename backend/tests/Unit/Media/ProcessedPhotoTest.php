<?php

declare(strict_types=1);

namespace Tests\Unit\Media;

use App\Modules\Media\Application\ProcessedPhoto;
use Illuminate\Validation\ValidationException;
use Symfony\Component\Process\Process;
use Tests\TestCase;

final class ProcessedPhotoTest extends TestCase
{
    public function test_spoofed_image_is_rejected_before_decoder(): void
    {
        $this->expectException(ValidationException::class);
        (new ProcessedPhoto())->clean('<?php echo "private-canary";', 'processed');
    }

    public function test_decoded_image_is_reencoded_without_appended_metadata(): void
    {
        if (! extension_loaded('gd')) {
            self::markTestSkipped('GD is required by the media runtime image.');
        }
        $image = imagecreatetruecolor(12, 8);
        ob_start();
        imagejpeg($image, null, 95);
        $bytes = (string) ob_get_clean();
        $result = (new ProcessedPhoto())->clean($bytes . 'PRIVATE_METADATA_CANARY', 'processed');
        self::assertSame(12, $result->width);
        self::assertSame(8, $result->height);
        self::assertStringNotContainsString('PRIVATE_METADATA_CANARY', $result->bytes);
        self::assertSame('image/jpeg', $result->mime);
    }
    public function test_thumbnail_and_processed_edges_are_bounded_before_decode(): void
    {
        $image = imagecreatetruecolor(321, 1);
        ob_start();
        imagejpeg($image);
        $bytes = (string) ob_get_clean();
        $this->expectException(ValidationException::class);
        (new ProcessedPhoto())->clean($bytes, 'thumbnail');
    }

    public function test_truncated_jpeg_is_not_accepted_as_a_successful_decode(): void
    {
        $image = imagecreatetruecolor(12, 8);
        ob_start();
        imagejpeg($image);
        $bytes = (string) ob_get_clean();
        $this->expectException(ValidationException::class);
        (new ProcessedPhoto())->clean(substr($bytes, 0, -2), 'processed');
    }

    public function test_webp_format_is_preserved_and_animation_is_rejected(): void
    {
        $image = imagecreatetruecolor(12, 8);
        ob_start();
        imagewebp($image);
        $bytes = (string) ob_get_clean();
        $result = (new ProcessedPhoto())->clean($bytes, 'processed');
        self::assertSame('image/webp', $result->mime);
        $animated = substr($bytes, 0, 4) . pack('V', strlen($bytes)) . substr($bytes, 8) . 'ANIM' . pack('V', 0);
        $this->expectException(ValidationException::class);
        (new ProcessedPhoto())->clean($animated, 'processed');
    }

    public function test_webp_above_the_measured_native_memory_pixel_budget_is_rejected(): void
    {
        // Isolate native fixture encoding from the full suite's accumulated framework/schema memory.
        $path = tempnam(sys_get_temp_dir(), 'fishtactix-webp-boundary-');
        self::assertIsString($path);
        try {
            $process = new Process([PHP_BINARY, '-d', 'memory_limit=512M', __DIR__ . '/../../Support/Media/oversized_webp_fixture_worker.php', $path]);
            $process->setTimeout(30);
            $process->run();
            self::assertTrue($process->isSuccessful(), 'The bounded synthetic WebP encoder failed.');
            $metadata = json_decode($process->getOutput(), true, flags: JSON_THROW_ON_ERROR);
            self::assertSame([2049, 2048, 15], [$metadata['width'], $metadata['height'], $metadata['quality']]);
            self::assertLessThanOrEqual(8388608, $metadata['bytes']);
            $bytes = file_get_contents($path, false, null, 0, 8388609);
            self::assertIsString($bytes);
            $info = getimagesizefromstring($bytes);
            self::assertIsArray($info);
            self::assertSame([2049, 2048, 'image/webp'], [$info[0], $info[1], $info['mime']]);
            $this->expectException(ValidationException::class);
            (new ProcessedPhoto())->clean($bytes, 'processed');
        } finally {
            @unlink($path);
        }
    }

}
