<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Domain\WaterbodyId;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;

/** A square lake of 0.01° at (lon, lat). */
function imageLake(string $id, float $lon, float $lat, ?string $name = null): string
{
    return json_encode([
        'type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[$lon, $lat], [$lon + 0.01, $lat], [$lon + 0.01, $lat + 0.01], [$lon, $lat + 0.01], [$lon, $lat]]]],
        'properties' => [
            'source' => 'hydrolakes-v10', 'source_id' => $id, 'name' => $name, 'country_code' => 'FI', 'country_name' => 'Finland',
            'kind' => 'lake', 'area_m2' => 600_000.0, 'shore_length_m' => 4000.0, 'volume_m3' => null, 'volume_status' => null,
            'depth_avg_m' => null, 'depth_avg_status' => null, 'elevation_m' => 90.0,
        ],
    ], JSON_THROW_ON_ERROR);
}

/**
 * A manifest and its pictures in a temporary directory.
 *
 * @param list<array<string, mixed>> $lines
 */
function pictureManifest(array $lines): string
{
    $dir = sys_get_temp_dir() . '/pictures-' . bin2hex(random_bytes(4));
    mkdir($dir);
    foreach ($lines as $line) {
        if (is_string($line['file'] ?? null)) {
            file_put_contents($dir . '/' . $line['file'], 'RIFF....WEBPVP8 ' . $line['file']);
        }
    }
    file_put_contents($dir . '/manifest.ndjson', implode("\n", array_map(static fn(array $l): string => json_encode($l, JSON_THROW_ON_ERROR), $lines)) . "\n");

    return $dir . '/manifest.ndjson';
}

/** @return array<string, mixed> */
function pictureLine(string $waterbodyId, string $kind, array $overrides = []): array
{
    return [
        'waterbody_id' => $waterbodyId, 'kind' => $kind, 'file' => "{$waterbodyId}-{$kind}.webp", 'width' => 640, 'height' => 360,
        'source' => $kind === 'photo' ? 'wikimedia-commons' : 'copernicus-sentinel-2',
        'source_ref' => null, 'author' => $kind === 'photo' ? 'Azza470' : null,
        'licence' => $kind === 'photo' ? 'CC BY-SA 3.0' : 'Copernicus Sentinel data licence', 'licence_url' => null,
        'attribution' => $kind === 'photo' ? 'Photo: Azza470, CC BY-SA 3.0, via Wikimedia Commons' : 'Contains modified Copernicus Sentinel data 2025',
        'captured_on' => '2025-07-17', ...$overrides,
    ];
}

beforeEach(function (): void {
    Storage::fake('media-public');
    app(WaterbodyImporter::class)->import([
        imageLake('a', 25.0, 62.0, 'Liikajärvi'),
        imageLake('b', 25.1, 62.0),
    ]);
    $this->lakeA = WaterbodyId::for('hydrolakes-v10', 'a');
    $this->lakeB = WaterbodyId::for('hydrolakes-v10', 'b');
});

it('shows a photo before a satellite view, with its credit, and serves the file for a year', function (): void {
    $manifest = pictureManifest([
        pictureLine($this->lakeA, 'satellite'),
        pictureLine($this->lakeA, 'photo'),
        pictureLine($this->lakeB, 'satellite'),
        pictureLine('00000000-0000-5000-8000-000000000000', 'photo'),
    ]);

    $this->artisan('waterbody-images:import', ['manifest' => $manifest])
        ->expectsOutputToContain('3 pictures imported, 1 for unknown waterbodies skipped')
        ->assertSuccessful();

    $nearby = collect($this->getJson('/api/v1/waterbodies/nearby?lat=62.005&lon=25.005&radius_m=10000')->assertOk()->json('data'))->keyBy('id');
    $a = $nearby[$this->lakeA];
    expect($a['image']['kind'])->toBe('photo')
        ->and($a['image']['attribution'])->toBe('Photo: Azza470, CC BY-SA 3.0, via Wikimedia Commons')
        ->and($a['image']['url'])->toStartWith("/waterbodies/{$this->lakeA}/images/photo?v=")
        ->and($nearby[$this->lakeB]['image']['kind'])->toBe('satellite')
        ->and($nearby[$this->lakeB]['image']['attribution'])->toBe('Contains modified Copernicus Sentinel data 2025')
        ->and($a['outline_preview']['type'])->toBe('MultiPolygon');
    Storage::disk('media-public')->assertExists("waterbodies/{$this->lakeA}/photo.webp");

    $response = $this->get("/api/v1/waterbodies/{$this->lakeA}/images/photo");
    $response->assertOk()->assertHeader('Content-Type', 'image/webp');
    expect($response->headers->get('Cache-Control'))->toContain('max-age=31536000')
        ->and($response->getContent())->toContain("{$this->lakeA}-photo.webp");
    $this->getJson("/api/v1/waterbodies/{$this->lakeB}/images/photo")->assertNotFound();
    $this->getJson('/api/v1/waterbodies/not-a-uuid/images/photo')->assertNotFound();
});

it('has no picture until one is imported', function (): void {
    $this->getJson("/api/v1/waterbodies/{$this->lakeA}")->assertOk()->assertJsonPath('data.image', null);
});

it('refuses a picture without the facts its licence requires', function (): void {
    $manifest = pictureManifest([pictureLine($this->lakeA, 'photo', ['attribution' => ''])]);

    $this->artisan('waterbody-images:import', ['manifest' => $manifest])
        ->expectsOutputToContain('without the required picture facts')
        ->assertFailed();
    expect(DB::table('waterbody_images')->count())->toBe(0);
});

it('replaces a picture of the same kind on a new import', function (): void {
    $this->artisan('waterbody-images:import', ['manifest' => pictureManifest([pictureLine($this->lakeA, 'satellite')])])->assertSuccessful();
    $this->artisan('waterbody-images:import', ['manifest' => pictureManifest([pictureLine($this->lakeA, 'satellite', ['captured_on' => '2024-06-30'])])])->assertSuccessful();

    expect(DB::table('waterbody_images')->count())->toBe(1)
        ->and(DB::table('waterbody_images')->value('captured_on'))->toBe('2024-06-30');
});

it('matches open points to waterbodies: inside, or close by with the same name', function (): void {
    $dir = sys_get_temp_dir() . '/points-' . bin2hex(random_bytes(4));
    mkdir($dir);
    file_put_contents($dir . '/in.ndjson', implode("\n", [
        json_encode(['label' => 'Inside', 'latitude' => 62.005, 'longitude' => 25.005, 'file' => 'a.jpg'], JSON_THROW_ON_ERROR),
        // On the shore, 100 m outside, with the lake's name.
        json_encode(['label' => 'Liikajärvi', 'latitude' => 61.9991, 'longitude' => 25.005, 'file' => 'b.jpg'], JSON_THROW_ON_ERROR),
        // Close to lake b, but another name: not taken.
        json_encode(['label' => 'Muu järvi', 'latitude' => 61.9991, 'longitude' => 25.105, 'file' => 'c.jpg'], JSON_THROW_ON_ERROR),
    ]) . "\n");

    $this->artisan('waterbodies:match-points', ['input' => $dir . '/in.ndjson', 'output' => $dir . '/out.ndjson'])
        ->expectsOutputToContain('1 of 3 points matched')
        ->assertSuccessful();
    $out = array_map(static fn(string $l): array => json_decode($l, true), array_filter(explode("\n", (string) file_get_contents($dir . '/out.ndjson'))));
    expect($out)->toHaveCount(1)
        ->and($out[0]['waterbody_id'])->toBe($this->lakeA)
        ->and($out[0]['file'])->toBe('a.jpg');
});

it('exports frames with the best name and a light outline', function (): void {
    $file = sys_get_temp_dir() . '/frames-' . bin2hex(random_bytes(4)) . '.ndjson';

    $this->artisan('waterbodies:export-frames', ['output' => $file, '--country' => 'fi'])->assertSuccessful();

    $lines = array_map(static fn(string $l): array => json_decode($l, true), array_filter(explode("\n", (string) file_get_contents($file))));
    expect($lines)->toHaveCount(2)
        ->and(collect($lines)->firstWhere('id', $this->lakeA)['name'])->toBe('Liikajärvi')
        ->and($lines[0]['bbox'])->toHaveCount(4)
        ->and($lines[0]['outline']['type'])->toBe('MultiPolygon');
});
