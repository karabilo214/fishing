<?php

declare(strict_types=1);

// Generate only synthetic pixels in an independent bounded encoder process; never emit image bytes.
try {
    $path = $argv[1] ?? null;
    if (!is_string($path) || !is_file($path) || !is_writable($path)) {
        throw new RuntimeException('Fixture target unavailable.');
    }
    $image = imagecreatetruecolor(2049, 2048);
    if ($image === false || !imagewebp($image, $path, 15)) {
        throw new RuntimeException('Fixture encoder failed.');
    }
    unset($image);
    $info = getimagesize($path);
    if ($info === false || $info[0] !== 2049 || $info[1] !== 2048 || $info['mime'] !== 'image/webp') {
        throw new RuntimeException('Fixture geometry mismatch.');
    }
    echo json_encode(['width' => $info[0], 'height' => $info[1], 'bytes' => filesize($path), 'quality' => 15], JSON_THROW_ON_ERROR);
} catch (Throwable) {
    fwrite(STDERR, "Synthetic WebP fixture worker failed.\n");
    exit(1);
}
