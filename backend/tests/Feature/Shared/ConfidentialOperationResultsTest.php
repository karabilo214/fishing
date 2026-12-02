<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\OperationHandler;
use App\Shared\Infrastructure\Operations\Operation;
use App\Shared\Infrastructure\Operations\OperationResults;
use App\Shared\Infrastructure\Operations\RunOperation;

final class PlainMarkerOperation implements OperationHandler
{
    public function type(): string
    {
        return 'test.plain-marker';
    }
    public function queue(): string
    {
        return 'default';
    }
    public function handle(OperationContext $context): array
    {
        return ['_private_result_v1' => 'ordinary public handler field'];
    }
}

it('does not interpret a coincidental marker on a non-confidential handler', function (): void {
    app()->tag([PlainMarkerOperation::class], OperationHandler::TAG);
    $operation = (new Operation())->forceFill(['user_id' => User::factory()->create()->id, 'type' => 'test.plain-marker', 'status' => 'succeeded', 'payload' => [], 'result' => ['_private_result_v1' => 'ordinary public handler field']]);
    expect(app(OperationResults::class)->read($operation))->toBe(['_private_result_v1' => 'ordinary public handler field']);
});

it('can finalize a null-result failure after its handler has been removed', function (): void {
    $operation = Operation::create(['user_id' => User::factory()->create()->id, 'type' => 'test.removed-handler', 'status' => 'running', 'payload' => []]);
    (new RunOperation($operation->id))->failed(new RuntimeException('synthetic exhausted queue failure'));
    expect($operation->refresh()->status->value)->toBe('failed')->and($operation->result)->toBeNull();
    expect(app(OperationResults::class)->read($operation))->toBeNull();
});
