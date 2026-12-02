<?php

declare(strict_types=1);

require dirname(__DIR__, 3) . '/vendor/autoload.php';
$app = require dirname(__DIR__, 3) . '/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();

if (($argv[1] ?? '') === '--decode') {
    $bytes = file_get_contents($argv[2]);
    $clean = (new App\Modules\Media\Application\ProcessedPhoto())->clean($bytes, 'processed');
    $rss = getrusage()['ru_maxrss'];
    echo json_encode(['input_bytes' => strlen($bytes), 'stored_bytes' => strlen($clean->bytes), 'peak_php_bytes' => memory_get_peak_usage(true), 'peak_rss_kib' => $rss], JSON_THROW_ON_ERROR), PHP_EOL;
    exit($rss < 256 * 1024 ? 0 : 3);
}

// Fixture generation is a separate process: its encoder allocations are not production decode RSS.
$webp = ($argv[1] ?? 'jpeg') === 'webp';
$width = (int) ($argv[2] ?? 4096);
$height = (int) ($argv[3] ?? 3906);
$image = imagecreatetruecolor($width, $height);
for ($y = 0; $y < $height; $y += 2) {
    for ($x = 0; $x < $width; $x += 2) {
        $colour = (($x * 1103515245) ^ ($y * 2654435761)) & 0xffffff;
        imagefilledrectangle($image, $x, $y, $x + 1, $y + 1, $colour);
    }
}
$path = tempnam(sys_get_temp_dir(), 'media-memory-');
try {
    if ($webp) {
        imagewebp($image, $path, 15);
    } else {
        imagejpeg($image, $path, 15);
    }
    unset($image);
    if (filesize($path) > 8388608) {
        exit(2);
    }
    $process = new Symfony\Component\Process\Process([PHP_BINARY, '-d', 'memory_limit=256M', __FILE__, '--decode', $path]);
    $process->setTimeout(90);
    $process->run();
    echo $process->getOutput(), $process->getErrorOutput();
    $exit = $process->getExitCode();
} finally {
    unlink($path);
}
exit($exit);
