<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

/** Closed V1 task catalogue from product specification §18. */
enum AiTaskType: string
{
    case DailyRecommendation = 'DAILY_RECOMMENDATION';
    case TripRecommendation = 'TRIP_RECOMMENDATION';
    case WaterbodyAnalysis = 'WATERBODY_ANALYSIS';
    case PhotoAnalysis = 'PHOTO_ANALYSIS';
    case FishRecognition = 'FISH_RECOGNITION';
    case TackleRecognition = 'TACKLE_RECOGNITION';
    case ZoneEvaluation = 'ZONE_EVALUATION';
    case SessionRecommendation = 'SESSION_RECOMMENDATION';
    case NoBiteAnalysis = 'NO_BITE_ANALYSIS';
    case SessionSummary = 'SESSION_SUMMARY';
}
