<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Media\Application\MediaStore;
use App\Modules\Media\Domain\CleanPhoto;
use App\Modules\Tackle\Application\Sync\TackleSyncEntity;
use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Exceptions\ApiException;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

it('keeps an upload-pending photo deletion retryable after an unknown gear tombstone is created', function (): void {
    Http::preventStrayRequests();
    Storage::fake('media-private');
    $owner = User::factory()->create();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $owner->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $photoId = (string) Str::uuid();
    $gearId = (string) Str::uuid();
    $disk = Mockery::mock(Illuminate\Contracts\Filesystem\Filesystem::class);
    $disk->shouldReceive('put')->andThrow(new RuntimeException('Synthetic upload has not finished.'));
    $factory = Mockery::mock(Illuminate\Contracts\Filesystem\Factory::class);
    $factory->shouldReceive('disk')->with('media-private')->andReturn($disk);
    $upload = new MediaStore(app(Illuminate\Database\ConnectionInterface::class), $factory, app('config'));
    $clean = new CleanPhoto('synthetic', 'image/jpeg', 1, 1);
    try {
        $upload->upload($owner->id, $photoId, 'tackle', str_repeat('a', 64), str_repeat('b', 64), $clean, $clean);
        $this->fail('The fixture unexpectedly completed its upload.');
    } catch (ApiException $e) {
        expect($e->errorCode)->toBe('service_unavailable');
    }
    expect(DB::table('media')->where('id', $photoId)->value('state'))->toBe('pending');
    $first = $this->deleteJson('/api/v1/tackle/' . $gearId, ['base_version' => 0, 'delete_photos' => true, 'delete_photo_ids' => [$photoId]])
        ->assertOk()->assertJsonPath('data.deleted_photo_ids', [])->assertJsonPath('data.retained_photo_ids', [])->assertJsonPath('data.pending_photo_ids', [$photoId]);
    $version = $first->json('data.version');
    expect(DB::table('media')->where('id', $photoId)->value('deleted'))->toBeFalse();

    // Continue the original upload after the deletion request: its bytes were not cancelled or tombstoned.
    Storage::disk('media-private')->put($photoId . '/processed', $clean->bytes);
    Storage::disk('media-private')->put($photoId . '/thumbnail', $clean->bytes);
    DB::table('media')->where('id', $photoId)->update(['state' => 'ready']);
    $this->deleteJson('/api/v1/tackle/' . $gearId, ['base_version' => $version, 'delete_photos' => true])
        ->assertOk()->assertJsonPath('data.version', $version)->assertJsonPath('data.deleted_photo_ids', [$photoId])->assertJsonPath('data.retained_photo_ids', [])->assertJsonPath('data.pending_photo_ids', []);
    expect(DB::table('media')->where('id', $photoId)->value('deleted'))->toBeTrue();

    // A subsequent sync retry must also reevaluate the current media state, not replay the first pending outcome.
    $op = new SyncOperation((string) Str::uuid(), 'tackle', $gearId, SyncAction::Upsert, $version, ['deleted' => true, 'delete_photos' => true, 'delete_photo_ids' => [$photoId]]);
    $result = app(TackleSyncEntity::class)->apply($owner->id, $op);
    expect($result->version)->toBe($version);
    expect($result->record['pending_photo_ids'])->toBe([]);
    expect($result->record['deleted_photo_ids'])->toBe([$photoId]);
    Http::assertNothingSent();
});
