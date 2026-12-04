<?php

declare(strict_types=1);

use App\Modules\FishingSessions\Application\NoBite\NoBiteInputs;
use App\Shared\Contracts\Recommendation\DailyFacts;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use App\Shared\Contracts\Tackle\OwnedTackle;
use App\Shared\Contracts\Tackle\TackleInventory;

it('uses the explicitly selected context instead of the original place without inventing a local time zone', function (): void {
    $facts = new class implements DailyFacts {
        public ?DailyFactsRequest $request = null;
        public function collect(DailyFactsRequest $request): array
        {
            $this->request = $request;
            return ['schema' => 'daily-recommendation-facts/v1', 'collected_at' => $request->collectedAt->format(DATE_ATOM),
                'sections' => [], 'gaps' => []];
        }
    };
    $tackle = new class implements OwnedTackle {
        public function snapshot(string $ownerId): TackleInventory
        {
            return new TackleInventory([]);
        }
        public function eligible(string $ownerId, string $id): bool
        {
            return false;
        }
        public function inventory(string $ownerId): array
        {
            return [];
        }
    };
    $body = '10000000-0000-4000-8000-000000000001';
    $source = ['revision' => str_repeat('a', 64), 'input' => ['place_name' => 'PRIVATE_PLACE_CANARY', 'waterbody_id' => null,
        'timezone' => 'Europe/Helsinki', 'point' => ['latitude' => 0, 'longitude' => 0]], 'data' => ['elapsed_seconds' => 3600]];
    $input = (new NoBiteInputs($facts, $tackle))->build(
        $body,
        $body,
        'en',
        $source,
        new DateTimeImmutable('2026-12-04T23:30:00Z'),
        ['waterbody_id' => $body, 'selected_point' => ['latitude' => 61.25, 'longitude' => 24.5]],
    );
    expect($facts->request->waterbodyId)->toBe($body)
        ->and($facts->request->selectedPoint->latitude)->toBe(61.25)
        ->and($facts->request->selectedPoint->longitude)->toBe(24.5)
        ->and($facts->request->timezone)->toBe('UTC')->and($facts->request->date)->toBe('2026-12-04')
        ->and($input)->not->toContain('PRIVATE_PLACE_CANARY');
});
