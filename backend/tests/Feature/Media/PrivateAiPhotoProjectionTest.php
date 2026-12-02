<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Media\Application\AiPhotoProjector;
use App\Modules\Media\Application\MediaStore;
use App\Modules\Media\Application\PrivateAiPhotoService;
use App\Modules\Media\Domain\CleanPhoto;
use App\Shared\Contracts\Media\PrivateAiPhotos;
use App\Shared\Exceptions\ApiException;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

beforeEach(function (): void {
    Http::preventStrayRequests();
    Storage::fake('media-private');
    $this->owner = User::factory()->create();
    $this->id = (string) Str::uuid();
    $image = imagecreatetruecolor(40, 20);
    ob_start();
    imagejpeg($image, null, 100);
    $this->bytes = (string) ob_get_clean();
    unset($image);
    $photo = new CleanPhoto($this->bytes, 'image/jpeg', 40, 20);
    app(MediaStore::class)->upload($this->owner->id, $this->id, 'tackle', str_repeat('a', 64), str_repeat('b', 64), $photo, $photo);
});

it('binds projections to the actual canonical processed digest without persisting or calling AI', function (): void {
    $beforeFiles = Storage::disk('media-private')->allFiles();
    $beforeQuota = DB::table('media')->where('id', $this->id)->value('occupied_bytes');
    $result = app(PrivateAiPhotos::class)->project($this->owner->id, strtoupper($this->id), hash('sha256', $this->bytes));
    expect($result->sourceSha256)->toBe(hash('sha256', $this->bytes));
    expect($result->sha256)->toBe(hash('sha256', $result->bytes));
    expect([$result->width, $result->height])->toBe([40, 20]);
    expect(Storage::disk('media-private')->allFiles())->toBe($beforeFiles);
    expect(DB::table('media_variants')->where('media_id', $this->id)->count())->toBe(2);
    expect(DB::table('media')->where('id', $this->id)->value('occupied_bytes'))->toBe($beforeQuota);
    expect(fn() => app(PrivateAiPhotos::class)->project($this->owner->id, $this->id, str_repeat('a', 64)))->toThrow(ApiException::class);
    Http::assertNothingSent();
});

it('hides missing foreign deleted and not-ready sources identically', function (string $scenario): void {
    $id = $this->id;
    if ($scenario === 'missing') {
        $id = (string) Str::uuid();
    }
    if ($scenario === 'foreign') {
        $owner = User::factory()->create()->id;
    } else {
        $owner = $this->owner->id;
    }
    if ($scenario === 'deleted') {
        DB::table('media')->where('id', $id)->update(['deleted' => true]);
    }
    if ($scenario === 'pending') {
        DB::table('media')->where('id', $id)->update(['state' => 'pending']);
    }
    try {
        app(PrivateAiPhotos::class)->project($owner, $id);
        $this->fail('A private source was exposed.');
    } catch (ApiException $e) {
        expect($e->errorCode)->toBe('not_found');
        expect($e->getPrevious())->toBeNull();
    }
})->with(['missing', 'foreign', 'deleted', 'pending']);

it('fails closed for source integrity errors and sanitizes storage exceptions', function (string $scenario): void {
    if ($scenario === 'corrupt') {
        Storage::disk('media-private')->put($this->id . '/processed', 'PRIVATE_CORRUPT_CANARY');
    }
    if ($scenario === 'missing file') {
        Storage::disk('media-private')->delete($this->id . '/processed');
    }
    if ($scenario === 'bad dimensions') {
        DB::table('media_variants')->where('media_id', $this->id)->where('variant', 'processed')->update(['width' => 41]);
    }
    if ($scenario === 'metadata bytes too small') {
        DB::table('media_variants')->where('media_id', $this->id)->where('variant', 'processed')->update(['bytes' => 1]);
    }
    if ($scenario === 'storage exception') {
        $disk = Mockery::mock(Illuminate\Contracts\Filesystem\Filesystem::class);
        $disk->shouldReceive('readStream')->once()->andThrow(new RuntimeException('PRIVATE_PATH_CANARY'));
        $factory = Mockery::mock(Illuminate\Contracts\Filesystem\Factory::class);
        $factory->shouldReceive('disk')->with('media-private')->andReturn($disk);
        $service = new PrivateAiPhotoService(app(Illuminate\Database\ConnectionInterface::class), $factory, new AiPhotoProjector());
    } else {
        $service = app(PrivateAiPhotos::class);
    }
    try {
        $service->project($this->owner->id, $this->id);
        $this->fail('Invalid source bytes were accepted.');
    } catch (ApiException $e) {
        expect($e->errorCode)->toBe('service_unavailable');
        expect($e->getPrevious())->toBeNull();
        expect($e->getMessage())->not->toContain('PRIVATE_');
    }
})->with(['corrupt', 'missing file', 'bad dimensions', 'metadata bytes too small', 'storage exception']);
