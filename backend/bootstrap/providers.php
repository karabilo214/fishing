<?php

declare(strict_types=1);

use App\Modules\Admin\AdminServiceProvider;
use App\Modules\Ai\AiServiceProvider;
use App\Modules\Auth\AuthServiceProvider;
use App\Modules\Hydrology\HydrologyServiceProvider;
use App\Modules\Provider\ProviderServiceProvider;
use App\Modules\Quota\QuotaServiceProvider;
use App\Modules\Recommendation\RecommendationServiceProvider;
use App\Modules\User\UserServiceProvider;
use App\Modules\Waterbody\WaterbodyServiceProvider;
use App\Modules\Weather\WeatherServiceProvider;
use App\Providers\AppServiceProvider;
use App\Shared\Infrastructure\SharedServiceProvider;

return [
    App\Modules\FishingSessions\FishingSessionsServiceProvider::class,
    App\Modules\PhotoAnalysis\PhotoAnalysisServiceProvider::class,
    AppServiceProvider::class,
    SharedServiceProvider::class,

    App\Modules\Media\MediaServiceProvider::class,

    App\Modules\Tackle\TackleServiceProvider::class,
    App\Modules\Species\SpeciesServiceProvider::class,
    App\Modules\Catalogues\CataloguesServiceProvider::class,

    // Modules
    AuthServiceProvider::class,
    UserServiceProvider::class,
    AdminServiceProvider::class,
    ProviderServiceProvider::class,
    QuotaServiceProvider::class,
    AiServiceProvider::class,
    RecommendationServiceProvider::class,
    WeatherServiceProvider::class,
    HydrologyServiceProvider::class,
    WaterbodyServiceProvider::class,
    App\Modules\TripPlanning\TripPlanningServiceProvider::class,
];
