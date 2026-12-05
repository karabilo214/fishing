<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Generation;

use App\Modules\Ai\Application\Privacy\InputDisclosure;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;

/** Exact immutable pairs only; legacy text contracts remain independent of image transport. */
final class VisionContracts
{
    public static function disclosure(AiTaskConfiguration $configuration): ?string
    {
        $photoPair = match ($configuration->inputContractVersion) {
            'ai-place-photo-analysis-input/v1' => ['ai-place-photo-analysis-output/v1', InputDisclosure::PLACE_PHOTO_VERSION],
            'ai-place-photo-analysis-input/v2' => ['ai-place-photo-analysis-output/v2', InputDisclosure::CASTING_PHOTO_VERSION],
            'ai-place-photo-analysis-input/v3' => ['ai-place-photo-analysis-output/v2', InputDisclosure::COVERAGE_PHOTO_VERSION],
            'ai-place-photo-analysis-input/v4' => [
                in_array($configuration->outputContractVersion, ['ai-place-photo-analysis-output/v4', 'ai-place-photo-analysis-output/v5'], true)
                    ? $configuration->outputContractVersion
                    : 'ai-place-photo-analysis-output/v3',
                InputDisclosure::CONTEXT_PHOTO_VERSION,
            ],
            default => null,
        };
        if ($photoPair !== null || str_starts_with($configuration->outputContractVersion, 'ai-place-photo-analysis-output/')) {
            if ($configuration->task !== AiTaskType::PhotoAnalysis || $photoPair === null
                || $configuration->outputContractVersion !== $photoPair[0]) {
                throw new AiUnavailable();
            }
            return $photoPair[1];
        }
        foreach (['tackle' => AiTaskType::TackleRecognition,'fish' => AiTaskType::FishRecognition] as $kind => $task) {
            $input = 'ai-' . $kind . '-recognition-input/v1';
            $output = 'ai-' . $kind . '-recognition-output/v1';
            if ($configuration->inputContractVersion === $input || $configuration->outputContractVersion === $output) {
                if ($configuration->inputContractVersion !== $input || $configuration->outputContractVersion !== $output || $configuration->task !== $task) {
                    throw new AiUnavailable();
                }
                return $kind === 'fish' ? InputDisclosure::FISH_VISION_VERSION : InputDisclosure::VISION_VERSION;
            }
        }
        return null;
    }
}
