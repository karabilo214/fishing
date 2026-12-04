<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Application;

use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\AiUnavailable;
use stdClass;

/** Catalogue task registrations cannot interpret a selected-point snapshot. */
final class DailyRecommendationContract
{
    public const string SELECTED_POINT = 'ai-daily-point-input/v1';

    public static function selected(string $input): bool
    {
        $decoded = json_decode($input, flags: JSON_THROW_ON_ERROR);
        if (! $decoded instanceof stdClass || ! is_string($decoded->schema_version ?? null)) {
            throw new AiUnavailable();
        }
        return ($decoded->facts ?? null) instanceof stdClass && isset($decoded->facts->selected_point);
    }

    public static function version(string $input): string
    {
        $decoded = json_decode($input, flags: JSON_THROW_ON_ERROR);
        if (!$decoded instanceof stdClass || !is_string($decoded->schema_version ?? null)) {
            throw new AiUnavailable();
        }
        return $decoded->schema_version;
    }

    /** @param non-empty-list<AiTaskConfiguration> $configurations
     * @return non-empty-list<AiTaskConfiguration>
     */
    public static function configurations(array $configurations, bool $selected, ?string $requiredVersion = null): array
    {
        $matching = array_values(array_filter($configurations, static fn(AiTaskConfiguration $configuration): bool => $configuration->inputContractVersion === ($requiredVersion ?? $configurations[0]->inputContractVersion)
            && in_array($configuration->inputContractVersion, [$selected ? self::SELECTED_POINT : 'ai-input/v1', \App\Shared\Contracts\FishingHistory\PersonalHistory::INPUT_VERSION], true)));
        if ($matching === [] || count($matching) !== count($configurations)) {
            throw new AiUnavailable();
        }
        return $matching;
    }
}
