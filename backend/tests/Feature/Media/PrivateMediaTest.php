<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Media\Application\MediaStore;
use App\Modules\Media\Domain\CleanPhoto;
use App\Shared\Exceptions\ApiException;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

beforeEach(function (): void {
    Http::preventStrayRequests();
    Storage::fake('media-private');
});

function mediaUser(): User
{
    return User::factory()->create();
}

function mediaInput(string $id): array
{
    $image = imagecreatetruecolor(12, 8);
    ob_start();
    imagejpeg($image, null, 95);
    $bytes = (string) ob_get_clean();
    return ['id' => $id, 'purpose' => 'fish', 'processed_sha256' => hash('sha256', $bytes), 'thumbnail_sha256' => hash('sha256', $bytes), 'processed' => UploadedFile::fake()->createWithContent('private.jpg', $bytes), 'thumbnail' => UploadedFile::fake()->createWithContent('private-thumb.jpg', $bytes)];
}

it('protects guest uploads and private variant reads', function (): void {
    $this->postJson('/api/v1/media/upload', [])->assertUnauthorized();
    $this->getJson('/api/v1/media/' . Str::uuid())->assertUnauthorized();
});

it('persists cleaned variants with durable replay and prevents owner or tombstone resurrection', function (): void {
    $user = mediaUser();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $user->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $id = (string) Str::uuid();
    $saved = $this->post('/api/v1/media/upload', mediaInput($id), ['Accept' => 'application/json'])->assertCreated();
    $saved->assertJsonPath('data.visibility', 'private')->assertJsonCount(2, 'data.variants');
    $this->post('/api/v1/media/upload', mediaInput($id), ['Accept' => 'application/json'])->assertOk();
    expect(DB::table('media')->count())->toBe(1);
    $this->getJson('/api/v1/media/' . $id)->assertOk()->assertHeader('Cache-Control', 'no-store, private');
    $this->get('/api/v1/media/' . $id . '/variants/processed')->assertOk()->assertHeader('Content-Type', 'image/jpeg');
    $other = mediaUser();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $other->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $this->getJson('/api/v1/media/' . $id)->assertNotFound();
    $this->post('/api/v1/media/upload', mediaInput($id), ['Accept' => 'application/json'])->assertNotFound();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $user->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $version = $saved->json('data.version');
    $this->deleteJson('/api/v1/media/' . $id, ['base_version' => '999'])->assertConflict();
    $this->deleteJson('/api/v1/media/' . $id, ['base_version' => $version])->assertNoContent();
    $this->post('/api/v1/media/upload', mediaInput($id), ['Accept' => 'application/json'])->assertConflict();
    expect((int) DB::table('media')->sum('occupied_bytes'))->toBe(0);
    Storage::disk('media-private')->assertMissing($id . '/processed');
    Http::assertNothingSent();
});

it('rejects mismatched input hashes and hidden original metadata fields', function (): void {
    $other = mediaUser();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $other->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $input = mediaInput((string) Str::uuid());
    $input['processed_sha256'] = str_repeat('0', 64);
    $this->post('/api/v1/media/upload', $input, ['Accept' => 'application/json'])->assertUnprocessable()->assertJsonPath('code', 'media_checksum_mismatch');
    $input = mediaInput((string) Str::uuid());
    $input['original'] = 'private-canary';
    $this->post('/api/v1/media/upload', $input, ['Accept' => 'application/json'])->assertUnprocessable();
    expect(DB::table('media')->count())->toBe(0);
});

it('enforces final-byte quotas independently for owner and global totals including pending holds', function (): void {
    $owner = mediaUser();
    $store = app(MediaStore::class);
    $photo = new CleanPhoto('12345', 'image/jpeg', 1, 1);
    config(['media.owner_bytes' => 10, 'media.global_bytes' => 15]);
    $store->upload($owner->id, (string) Str::uuid(), 'fish', str_repeat('a', 64), str_repeat('b', 64), $photo, $photo);
    try {
        $store->upload($owner->id, (string) Str::uuid(), 'fish', str_repeat('a', 64), str_repeat('b', 64), $photo, $photo);
        $this->fail('Owner quota accepted duplicate bytes.');
    } catch (ApiException $e) {
        expect($e->errorCode)->toBe('media_storage_quota_exceeded');
    }
    $other = mediaUser();
    $this->expectException(ApiException::class);
    $store->upload($other->id, (string) Str::uuid(), 'fish', str_repeat('a', 64), str_repeat('b', 64), $photo, $photo);
});

it('preserves cleanup manifest and occupied bytes when an account is deleted', function (): void {
    $owner = mediaUser();
    $id = (string) Str::uuid();
    $store = app(MediaStore::class);
    $photo = new CleanPhoto('12345', 'image/jpeg', 1, 1);
    $store->upload($owner->id, $id, 'fish', str_repeat('a', 64), str_repeat('b', 64), $photo, $photo);
    $owner->delete();
    expect(DB::table('media')->where('id', $id)->value('user_id'))->toBeNull();
    expect((int) DB::table('media')->where('id', $id)->value('occupied_bytes'))->toBe(10);
    $store->cleanup();
    expect((int) DB::table('media')->where('id', $id)->value('occupied_bytes'))->toBe(0);
    Storage::disk('media-private')->assertMissing($id . '/processed');
});

it('does not refund a failed partial write until recovery removes every variant', function (): void {
    $owner = mediaUser();
    $id = (string) Str::uuid();
    $store = app(MediaStore::class);
    $photo = new CleanPhoto('12345', 'image/jpeg', 1, 1);
    $disk = Storage::disk('media-private');
    $bad = Mockery::mock(Illuminate\Contracts\Filesystem\Filesystem::class);
    $bad->shouldReceive('put')->once()->with($id . '/processed', '12345')->andReturnTrue();
    $bad->shouldReceive('put')->once()->with($id . '/thumbnail', '12345')->andThrow(new RuntimeException('PRIVATE_PATH_CANARY'));
    $factory = Mockery::mock(Illuminate\Contracts\Filesystem\Factory::class);
    $factory->shouldReceive('disk')->with('media-private')->andReturn($bad);
    $failing = new MediaStore(app(Illuminate\Database\ConnectionInterface::class), $factory, app('config'));
    try {
        $failing->upload($owner->id, $id, 'fish', str_repeat('a', 64), str_repeat('b', 64), $photo, $photo);
        $this->fail('Write failure was ignored.');
    } catch (ApiException $e) {
        expect($e->getPrevious())->toBeNull();
        expect($e->getMessage())->not->toContain('PRIVATE_PATH_CANARY');
    }
    expect((int) DB::table('media')->where('id', $id)->value('occupied_bytes'))->toBe(10);
    expect(DB::table('media')->where('id', $id)->value('state'))->toBe('pending');
    $store->cleanup();
    expect((int) DB::table('media')->where('id', $id)->value('occupied_bytes'))->toBe(10);
    // Simulate bytes left by the interrupted process, and explicitly abort only after requests drain.
    $disk->put($id . '/processed', '12345');
    $store->cleanup(includePending: true);
    expect((int) DB::table('media')->where('id', $id)->value('occupied_bytes'))->toBe(0);
    expect(DB::table('media')->where('id', $id)->value('deleted'))->toBeTrue();
    $disk->assertMissing($id . '/processed');
    expect(DB::table('media_variants')->where('media_id', $id)->count())->toBe(0);
    expect(DB::table('media')->where('id', $id)->value('processed_input_sha256'))->toBe(str_repeat('0', 64));
});

it('syncs immutable metadata and CAS tombstones without accepting binary replacement', function (): void {
    $owner = mediaUser();
    $id = (string) Str::uuid();
    $photo = new CleanPhoto('12345', 'image/jpeg', 1, 1);
    $store = app(MediaStore::class);
    $store->upload($owner->id, $id, 'fish', str_repeat('a', 64), str_repeat('b', 64), $photo, $photo);
    $sync = app(App\Modules\Media\Application\Sync\MediaSyncEntity::class);
    $changes = $sync->changes($owner->id, 0, 50);
    expect($changes)->toHaveCount(1);
    $version = $changes[0]->version;
    $upsert = new App\Shared\Contracts\Sync\SyncOperation((string) Str::uuid(), 'media', $id, App\Shared\Contracts\Sync\SyncAction::Upsert, $version, ['purpose' => 'tackle']);
    expect($sync->apply($owner->id, $upsert)->code)->toBe('media_upload_required');
    $delete = new App\Shared\Contracts\Sync\SyncOperation((string) Str::uuid(), 'media', $id, App\Shared\Contracts\Sync\SyncAction::Upsert, $version, ['deleted' => true]);
    expect($sync->apply($owner->id, $delete)->status)->toBe(App\Shared\Contracts\Sync\SyncStatus::Applied);
    expect($sync->changes($owner->id, 0, 50)[0]->data)->toBeNull();
    expect($sync->apply($owner->id, $delete)->status)->toBe(App\Shared\Contracts\Sync\SyncStatus::Conflict);
    $store->cleanup();
    expect((int) DB::table('media')->where('id', $id)->value('occupied_bytes'))->toBe(0);
});

it('retains occupied quota on physical delete failure and releases it only after successful recovery', function (): void {
    $owner = mediaUser();
    $id = (string) Str::uuid();
    $store = app(MediaStore::class);
    $photo = new CleanPhoto('12345', 'image/jpeg', 1, 1);
    $result = $store->upload($owner->id, strtoupper($id), 'fish', str_repeat('a', 64), str_repeat('b', 64), $photo, $photo);
    expect($store->download($owner->id, strtolower($id), 'processed')['bytes'])->toBe('12345');
    $disk = Mockery::mock(Illuminate\Contracts\Filesystem\Filesystem::class);
    $disk->shouldReceive('exists')->andReturnTrue();
    $disk->shouldReceive('delete')->andThrow(new RuntimeException('PRIVATE_DELETE_PATH_CANARY'));
    $factory = Mockery::mock(Illuminate\Contracts\Filesystem\Factory::class);
    $factory->shouldReceive('disk')->with('media-private')->andReturn($disk);
    $bad = new MediaStore(app(Illuminate\Database\ConnectionInterface::class), $factory, app('config'));
    $bad->delete($owner->id, $id, $result['record']['version']);
    expect((int) DB::table('media')->where('id', $id)->value('occupied_bytes'))->toBe(10);
    expect($bad->cleanup())->toBeFalse();
    expect($store->cleanup())->toBeTrue();
    expect((int) DB::table('media')->where('id', $id)->value('occupied_bytes'))->toBe(0);
});
