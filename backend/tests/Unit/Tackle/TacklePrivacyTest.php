<?php

declare(strict_types=1);

namespace Tests\Unit\Tackle;

use App\Modules\Tackle\Application\TackleRules;
use App\Modules\Tackle\Application\TackleStore;
use App\Shared\Contracts\Media\MediaAttachments;
use App\Shared\Exceptions\ApiException;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Database\QueryException;
use Mockery;
use PDOException;
use Tests\TestCase;

final class TacklePrivacyTest extends TestCase
{
    public function test_storage_failure_does_not_expose_private_name_or_note_bindings(): void
    {
        $db = Mockery::mock(ConnectionInterface::class);
        $db->shouldReceive('transaction')->once()->andThrow(new QueryException('testing', 'INSERT INTO user_tackle (name) VALUES (?)', ['PRIVATE_TACKLE_CANARY'], new PDOException('PRIVATE_TACKLE_CANARY')));
        $media = Mockery::mock(MediaAttachments::class);
        $store = new TackleStore($db, app(TackleRules::class), $media, Mockery::mock(\App\Shared\Contracts\Media\MediaReferences::class));
        try {
            $store->create('11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222', ['name' => 'PRIVATE_TACKLE_CANARY', 'category' => 'other']);
            self::fail('The storage failure was ignored.');
        } catch (ApiException $e) {
            self::assertSame('service_unavailable', $e->errorCode);
            self::assertNull($e->getPrevious());
            self::assertStringNotContainsString('PRIVATE_TACKLE_CANARY', $e->getMessage());
        }
    }
}
