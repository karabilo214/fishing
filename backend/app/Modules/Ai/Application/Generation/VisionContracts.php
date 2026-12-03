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
        if ($configuration->inputContractVersion === 'ai-place-photo-analysis-input/v1' || $configuration->outputContractVersion === 'ai-place-photo-analysis-output/v1') {
            if ($configuration->task !== AiTaskType::PhotoAnalysis || $configuration->inputContractVersion !== 'ai-place-photo-analysis-input/v1'
                || $configuration->outputContractVersion !== 'ai-place-photo-analysis-output/v1') {
                throw new AiUnavailable();
            }
            return InputDisclosure::PLACE_PHOTO_VERSION;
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
