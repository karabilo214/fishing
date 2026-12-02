<?php

declare(strict_types=1);

use App\Modules\Media\Application\AiPhotoProjector;

require dirname(__DIR__, 3) . '/vendor/autoload.php';

// Synthetic pixels only; emit measurements, never image bytes or decoder details.
try {
    $image = imagecreatetruecolor(4096, 3906);
    for ($y = 0; $y < 3906; $y += 2) {
        for ($x = 0; $x < 4096; $x += 2) {
            imagefilledrectangle($image, $x, $y, $x + 1, $y + 1, (($x * 1103515245) ^ ($y * 2654435761)) & 0xffffff);
        }
    }
    ob_start();
    imagejpeg($image, null, 15);
    $small = (string) ob_get_clean();
    unset($image);
    $inputBytes = strlen($small);
    $decoded = imagecreatefromstring($small);
    ob_start();
    imagejpeg($decoded, null, 100);
    $canonical = (string) ob_get_clean();
    unset($decoded, $small);
    $result = (new AiPhotoProjector())->render($canonical, 'image/jpeg', hash('sha256', $canonical), 4096, 3906);
    echo json_encode(['input_bytes' => $inputBytes, 'canonical_bytes' => strlen($canonical),
        'width' => $result->width, 'height' => $result->height,
        'source_digest_matches' => hash_equals(hash('sha256', $canonical), $result->sourceSha256),
        'output_bytes' => strlen($result->bytes)], JSON_THROW_ON_ERROR);
} catch (Throwable) {
    fwrite(STDERR, "Projection worker failed.\n");
    exit(1);
}
