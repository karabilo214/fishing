<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use Illuminate\Contracts\Filesystem\Filesystem;
use Illuminate\Database\ConnectionInterface;
use InvalidArgumentException;

/**
 * Imports pictures prepared by tools/geodata (a manifest line per picture, the files next to
 * it) into the public media disk and `waterbody_images`. A line without the licence facts its
 * source requires is rejected; nothing is guessed.
 */
final readonly class WaterbodyImagesImporter
{
    public const array KINDS = ['photo', 'satellite'];

    private const int MAX_BYTES = 1_000_000;

    public function __construct(private ConnectionInterface $db, private Filesystem $media) {}

    /**
     * @param iterable<array<string, mixed>> $lines manifest lines
     * @return array{imported: int, skipped: int}
     */
    public function import(iterable $lines, string $directory): array
    {
        $imported = 0;
        $skipped = 0;
        foreach ($lines as $line) {
            $id = self::text($line, 'waterbody_id');
            $kind = self::text($line, 'kind');
            $file = self::text($line, 'file');
            $licence = self::text($line, 'licence');
            $attribution = self::text($line, 'attribution');
            $source = self::text($line, 'source');
            $width = $line['width'] ?? null;
            $height = $line['height'] ?? null;
            if ($id === null || $file === null || $licence === null || $attribution === null || $source === null
                || ! in_array($kind, self::KINDS, true) || ! is_int($width) || ! is_int($height)
                || str_contains($file, '/') || str_contains($file, '\\') || ! str_ends_with($file, '.webp')) {
                throw new InvalidArgumentException('Manifest line without the required picture facts.');
            }
            $path = rtrim($directory, '/') . '/' . $file;
            if (! is_file($path) || filesize($path) > self::MAX_BYTES) {
                throw new InvalidArgumentException("Picture {$file} is missing or too large.");
            }
            if ($this->db->table('waterbodies')->where('id', $id)->doesntExist()) {
                $skipped++;

                continue;
            }
            $sha = (string) hash_file('sha256', $path);
            $target = "waterbodies/{$id}/{$kind}.webp";
            $this->media->put($target, (string) file_get_contents($path));
            $this->db->statement(
                'INSERT INTO waterbody_images (waterbody_id, kind, path, sha256, width, height, source, source_ref, author,
                    licence, licence_url, attribution, captured_on)
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                 ON CONFLICT (waterbody_id, kind) DO UPDATE SET path = EXCLUDED.path, sha256 = EXCLUDED.sha256,
                    width = EXCLUDED.width, height = EXCLUDED.height, source = EXCLUDED.source, source_ref = EXCLUDED.source_ref,
                    author = EXCLUDED.author, licence = EXCLUDED.licence, licence_url = EXCLUDED.licence_url,
                    attribution = EXCLUDED.attribution, captured_on = EXCLUDED.captured_on, created_at = now()',
                [
                    $id, $kind, $target, $sha, $width, $height, mb_substr($source, 0, 64),
                    self::cut(self::text($line, 'source_ref'), 500), self::cut(self::text($line, 'author'), 500),
                    mb_substr($licence, 0, 100), self::cut(self::text($line, 'licence_url'), 500), mb_substr($attribution, 0, 500),
                    self::date(self::text($line, 'captured_on')),
                ],
            );
            $imported++;
        }

        return ['imported' => $imported, 'skipped' => $skipped];
    }

    /** @param array<string, mixed> $line */
    private static function text(array $line, string $key): ?string
    {
        $value = $line[$key] ?? null;

        return is_string($value) && trim($value) !== '' ? trim($value) : null;
    }

    private static function cut(?string $value, int $length): ?string
    {
        return $value === null ? null : mb_substr($value, 0, $length);
    }

    private static function date(?string $value): ?string
    {
        return $value !== null && preg_match('/^\d{4}-\d{2}-\d{2}$/', $value) === 1 ? $value : null;
    }
}
