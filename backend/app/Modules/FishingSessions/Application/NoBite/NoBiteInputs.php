<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application\NoBite;

use App\Shared\Contracts\FishingHistory\ActiveFishingAdvice;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Recommendation\DailyFacts;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use App\Shared\Contracts\Recommendation\FactSection;
use App\Shared\Contracts\Recommendation\IanaTimezone;
use App\Shared\Contracts\Tackle\OwnedTackle;
use DateTimeImmutable;
use DateTimeZone;

final readonly class NoBiteInputs
{
    public function __construct(private DailyFacts $facts, private OwnedTackle $tackle) {}

    /** @param array{revision:string,input:array<string,mixed>,data:array<string,mixed>} $source
     * @param array<string,mixed> $scope
     */
    public function build(string $owner, string $session, string $language, array $source, DateTimeImmutable $at, array $scope = []): string
    {
        $input = $source['input'];
        $scope = NoBiteScope::normalize($scope);
        if (array_key_exists('waterbody_id', $scope)) {
            $input['waterbody_id'] = $scope['waterbody_id'];
            $input['section'] = null;
            $input['point'] = $scope['selected_point'];
            $input['timezone'] = null;
        }
        $waterbody = $input['waterbody_id'] ?? null;
        $zone = IanaTimezone::resolve($input['timezone'] ?? null) ?? new DateTimeZone('UTC');
        $point = (array) ($input['section'] ?? $input['point'] ?? []);
        if (is_string($waterbody)) {
            $selected = isset($point['latitude'], $point['longitude']) && is_numeric($point['latitude']) && is_numeric($point['longitude'])
                ? new GeoPoint((float) $point['latitude'], (float) $point['longitude']) : null;
            $facts = $this->facts->collect(new DailyFactsRequest($waterbody, $at->setTimezone($zone)->format('Y-m-d'), $zone->getName(), $at, $owner, $selected));
        } else {
            $sections = [];
            foreach (['waterbody', 'weather', 'astronomy', 'hydrology', 'depths', 'regulations', 'accessibility'] as $name) {
                $sections[$name] = FactSection::missing('session_context_unknown')->toArray($at);
            }
            $facts = ['schema' => 'ai-facts/v1', 'collected_at' => $at->format(DATE_ATOM), 'sections' => $sections, 'gaps' => array_keys($sections)];
        }
        /** @var array{sections:array<string,mixed>,gaps:list<string>} $facts */
        $inventory = $this->tackle->snapshot($owner);
        $facts['sections']['tackle'] = $inventory->facts()->toArray($at);
        $facts['sections']['session'] = FactSection::known($source['data'], [['id' => 'user_reported_active_session']])->toArray($at);
        return json_encode(['schema_version' => ActiveFishingAdvice::INPUT, 'task_type' => 'NO_BITE_ANALYSIS', 'language' => $language,
            'request_context_digest' => NoBiteScope::digest($scope), 'session_reference' => ['id' => $session, 'revision' => $source['revision']],
            'facts' => $facts, 'relevant_history' => [], 'tackle' => $inventory->contextRecords(), 'constraints' => [], 'photos' => []], JSON_THROW_ON_ERROR);
    }
}
