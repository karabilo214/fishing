<?php

declare(strict_types=1);

namespace Tests\Unit\Media;

use PHPUnit\Framework\TestCase;
use Symfony\Component\Process\Process;

final class ProcessedPhotoMemoryTest extends TestCase
{
    #[\PHPUnit\Framework\Attributes\DataProvider('formats')]
    public function test_largest_supported_decode_stays_inside_production_memory_budget(string $format, string $width, string $height): void
    {
        if (! extension_loaded('gd')) {
            self::markTestSkipped('GD is required by the media runtime image.');
        }
        $process = new Process([PHP_BINARY, '-d', 'memory_limit=256M', dirname(__DIR__, 2) . '/Support/Media/decode_memory.php', $format, $width, $height]);
        $process->setTimeout(90);
        $process->run();
        self::assertSame(0, $process->getExitCode(), $process->getOutput() . $process->getErrorOutput());
        /** @var array{peak_rss_kib:int} $result */
        $result = json_decode($process->getOutput(), true, flags: JSON_THROW_ON_ERROR);
        self::assertLessThan(256 * 1024, $result['peak_rss_kib']);
    }
    /** @return array<string,array{string,string,string}> */
    public static function formats(): array
    {
        return ['jpeg 16Mpx' => ['jpeg', '4096', '3906'], 'webp 4.2Mpx' => ['webp', '2048', '2048']];
    }

}
