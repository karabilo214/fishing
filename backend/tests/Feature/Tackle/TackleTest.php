<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;

beforeEach(function (): void {
    Http::preventStrayRequests();
});

it('exposes the approved seven-category catalogue without requiring an account', function (): void {
    $this->getJson('/api/v1/tackle/categories')->assertOk()->assertJsonCount(7, 'data')->assertJsonPath('schema_version', 'tackle-catalog/v1')->assertJsonPath('data.0.id', 'rods')->assertJsonPath('data.0.labels.ru', 'Удилища');
    $this->postJson('/api/v1/tackle', [])->assertUnauthorized();
});

it('preserves manual inventory through partial CAS edits durable create retries and owner checks', function (): void {
    $owner = User::factory()->create();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $owner->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $input = ['id' => (string) Str::uuid(), 'category' => 'rods', 'name' => 'Private rod', 'length_m' => 2.4, 'notes' => 'PRIVATE_NOTE'];
    $saved = $this->postJson('/api/v1/tackle', $input)->assertCreated()->assertJsonPath('data.quantity', 1)->assertJsonPath('data.available', true)->assertJsonPath('data.archived', false);
    $id = $input['id'];
    $this->patchJson('/api/v1/tackle/' . $id, ['base_version' => $saved->json('data.version'), 'quantity' => 0])->assertOk()->assertJsonPath('data.length_m', 2.4)->assertJsonPath('data.notes', 'PRIVATE_NOTE');
    $this->patchJson('/api/v1/tackle/' . $id, ['base_version' => $saved->json('data.version'), 'name' => 'stale'])->assertConflict();
    $this->postJson('/api/v1/tackle', $input)->assertOk()->assertJsonPath('data.quantity', 0);
    $this->postJson('/api/v1/tackle', [...$input, 'name' => 'changed'])->assertConflict();
    $other = User::factory()->create();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $other->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $this->getJson('/api/v1/tackle/' . $id)->assertNotFound();
    $this->patchJson('/api/v1/tackle/' . $id, ['base_version' => 1, 'quantity' => 1])->assertNotFound();
    Http::assertNothingSent();
});

it('preserves shared photos and deletes only explicitly selected safe owner variants', function (): void {
    $owner = User::factory()->create();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $owner->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    Illuminate\Support\Facades\Storage::fake('media-private');
    $photo = (string) Str::uuid();
    $clean = new App\Modules\Media\Domain\CleanPhoto('synthetic', 'image/jpeg', 1, 1);
    app(App\Modules\Media\Application\MediaStore::class)->upload($owner->id, $photo, 'tackle', str_repeat('a', 64), str_repeat('b', 64), $clean, $clean);
    $first = $this->postJson('/api/v1/tackle', ['id' => (string) Str::uuid(), 'category' => 'hooks', 'name' => 'First', 'photo_ids' => [$photo]])->assertCreated()->json('data');
    $second = $this->postJson('/api/v1/tackle', ['id' => (string) Str::uuid(), 'category' => 'rigs', 'name' => 'Second', 'photo_ids' => [$photo]])->assertCreated()->json('data');
    $this->deleteJson('/api/v1/tackle/' . $first['id'], ['base_version' => $first['version'], 'delete_photos' => true])->assertOk()->assertJsonPath('data.deleted_photo_ids', [])->assertJsonPath('data.retained_photo_ids', [$photo]);
    expect(app(App\Shared\Contracts\Media\PrivateMedia::class)->owns($owner->id, $photo))->toBeTrue();
    $this->deleteJson('/api/v1/tackle/' . $second['id'], ['base_version' => $second['version'], 'delete_photos' => true, 'delete_photo_ids' => [$photo]])->assertOk()->assertJsonPath('data.deleted_photo_ids', [$photo]);
    expect(app(App\Shared\Contracts\Media\PrivateMedia::class)->owns($owner->id, $photo))->toBeFalse();
    $this->postJson('/api/v1/tackle', ['id' => (string) Str::uuid(), 'category' => 'other', 'name' => 'Late link', 'photo_ids' => [$photo]])->assertUnprocessable();
});

it('records unknown UUID deletion before late create and safely removes uploaded unattached candidates', function (): void {
    $owner = User::factory()->create();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $owner->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    Illuminate\Support\Facades\Storage::fake('media-private');
    $photo = (string) Str::uuid();
    $clean = new App\Modules\Media\Domain\CleanPhoto('synthetic', 'image/jpeg', 1, 1);
    app(App\Modules\Media\Application\MediaStore::class)->upload($owner->id, $photo, 'tackle', str_repeat('a', 64), str_repeat('b', 64), $clean, $clean);
    $id = (string) Str::uuid();
    $foreign = (string) Str::uuid();
    $other = User::factory()->create();
    app(App\Modules\Media\Application\MediaStore::class)->upload($other->id, $foreign, 'tackle', str_repeat('c', 64), str_repeat('d', 64), $clean, $clean);
    $this->deleteJson('/api/v1/tackle/' . $id, ['base_version' => 0, 'delete_photos' => true, 'delete_photo_ids' => [$photo, $foreign]])->assertOk()->assertJsonPath('data.deleted_photo_ids', [$photo])->assertJsonPath('data.retained_photo_ids', [])->assertJsonPath('data.pending_photo_ids', [$foreign]);
    expect(app(App\Shared\Contracts\Media\PrivateMedia::class)->owns($other->id, $foreign))->toBeTrue();
    $this->postJson('/api/v1/tackle', ['id' => $id, 'category' => 'other', 'name' => 'Late create'])->assertConflict();
});

it('merges sync partial fields retains manual data and rejects absent foreign or unavailable AI tackle', function (): void {
    $owner = User::factory()->create();
    $other = User::factory()->create();
    $store = app(App\Modules\Tackle\Application\TackleStore::class);
    $id = (string) Str::uuid();
    $record = $store->create($owner->id, $id, ['category' => 'rods', 'name' => 'PRIVATE_NAME', 'notes' => 'PRIVATE_NOTES', 'length_m' => 2.4])['record'];
    $sync = app(App\Modules\Tackle\Application\Sync\TackleSyncEntity::class);
    $op = new App\Shared\Contracts\Sync\SyncOperation((string) Str::uuid(), 'tackle', $id, App\Shared\Contracts\Sync\SyncAction::Upsert, $record['version'], ['quantity' => 2]);
    $result = $sync->apply($owner->id, $op);
    expect($result->record['name'])->toBe('PRIVATE_NAME');
    expect($result->record['length_m'])->toBe(2.4);
    expect($result->record['quantity'])->toBe(2);
    $verifier = app(App\Modules\Tackle\Application\Ai\TackleObjectVerifier::class);
    expect($verifier->allows($owner->id, $id, null, null))->toBeTrue();
    expect($verifier->allows($other->id, $id, null, null))->toBeFalse();
    expect($verifier->allows($owner->id, (string) Str::uuid(), null, null))->toBeFalse();
    expect(json_encode($store->inventory($owner->id)))->not->toContain('PRIVATE_NAME')->not->toContain('PRIVATE_NOTES');
    foreach ([['quantity' => 0], ['quantity' => 1, 'available' => false], ['available' => true, 'archived' => true]] as $patch) {
        $updated = $store->update($owner->id, $id, $store->get($owner->id, $id)['version'], $patch);
        expect($verifier->allows($owner->id, $id, null, null))->toBeFalse();
    }
});

it('collects only eligible owner inventory facts and rejects references after availability changes', function (): void {
    $owner = User::factory()->create();
    $store = app(App\Modules\Tackle\Application\TackleStore::class);
    $id = (string) Str::uuid();
    $record = $store->create($owner->id, $id, ['category' => 'rods', 'name' => 'PRIVATE_CANARY', 'notes' => 'PRIVATE_CANARY', 'type' => 'PRIVATE_CANARY', 'length_m' => 2.4])['record'];
    $factsSource = app(App\Modules\Tackle\Application\Facts\TackleFacts::class);
    $request = new App\Shared\Contracts\Recommendation\DailyFactsRequest((string) Str::uuid(), '2026-12-03', 'UTC', new DateTimeImmutable('2026-12-03T00:00:00Z'), $owner->id);
    $facts = $factsSource->collect($request, new App\Shared\Contracts\Providers\GeoPoint(0, 0));
    expect($facts['tackle']->data['available_items_count'])->toBe(1);
    expect($facts['tackle']->data['items'])->toHaveCount(1);
    expect(json_encode($facts['tackle']->toArray($request->collectedAt)))->not->toContain('PRIVATE_CANARY', $owner->id, $id);
    $input = json_decode(Tests\Support\AiContractFixture::json(Tests\Support\AiContractFixture::input(App\Shared\Contracts\Ai\AiTaskType::SessionSummary)), flags: JSON_THROW_ON_ERROR);
    $input->tackle = [(object) ['id' => $id, 'data' => (object) ['category' => 'rods', 'quantity' => 1], 'source_ids' => []]];
    $snapshot = new App\Modules\Ai\Application\Validation\FactSnapshot($input->facts, Carbon\CarbonImmutable::now('UTC'));
    $context = new App\Shared\Contracts\Operations\OperationContext((string) Str::uuid(), $owner->id, []);
    $references = app(App\Modules\Ai\Application\Validation\ReferenceChecks::class);
    expect($references->input($context, $input, $snapshot)['tackle'])->toBe([$id]);
    $store->update($owner->id, $id, $record['version'], ['archived' => true]);
    expect($factsSource->collect($request, new App\Shared\Contracts\Providers\GeoPoint(0, 0))['tackle']->data)->toBe(['available_items_count' => 0, 'items' => []]);
    expect(fn() => $references->input($context, $input, $snapshot))->toThrow(App\Shared\Contracts\Ai\AiResponseRejected::class);
    Http::assertNothingSent();
});

it('stores a complete working-depth range in metres and preserves legacy retries', function (): void {
    $owner = User::factory()->create();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $owner->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $id = (string) Str::uuid();
    $legacy = ['category' => 'rigs', 'name' => 'Rig', 'quantity' => 1, 'available' => true, 'archived' => false, 'photo_ids' => [],
        'type' => null, 'color' => null, 'size' => null, 'material' => null, 'manufacturer' => null, 'model' => null, 'notes' => null, 'length_m' => null, 'weight_kg' => null];
    $input = [...$legacy, 'id' => $id];
    $saved = $this->postJson('/api/v1/tackle', $input)->assertCreated();
    ksort($legacy);
    expect(Illuminate\Support\Facades\DB::table('user_tackle')->where('id', $id)->value('create_sha256'))
        ->toBe(hash('sha256', json_encode($legacy, JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION)));
    $endpoint = '/api/v1/tackle/' . $id;
    foreach ([['min' => 5], ['min' => 5, 'max' => 4], ['min' => -1, 'max' => 2], ['min' => '0', 'max' => 3], ['min' => null, 'max' => 3]] as $bad) {
        $this->patchJson($endpoint, ['base_version' => $saved->json('data.version'), 'working_depth_m' => $bad])->assertUnprocessable();
    }
    $edited = $this->patchJson($endpoint, ['base_version' => $saved->json('data.version'), 'working_depth_m' => ['max' => 4.5, 'min' => 1.25]])
        ->assertOk()->assertJsonPath('data.working_depth_m.min', 1.25)->assertJsonPath('data.working_depth_m.max', 4.5);
    $this->postJson('/api/v1/tackle', [...$input, 'working_depth_m' => null])
        ->assertOk()->assertJsonPath('data.working_depth_m.max', 4.5);
    $this->patchJson($endpoint, ['base_version' => $edited->json('data.version'), 'working_depth_m' => null])
        ->assertOk()->assertJsonPath('data.working_depth_m', null);
});
