<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/** Kinds of external data providers in the registry (spec §3, §4). */
enum ProviderKind: string
{
    case Biodiversity = 'biodiversity';
    case Weather = 'weather';
    case WeatherAlerts = 'weather_alerts';
    case Hydrology = 'hydrology';
    case Map = 'map';
    case Satellite = 'satellite';
    case OfflineMap = 'offline_map';
    case Waterbody = 'waterbody';
    case Bathymetry = 'bathymetry';
    case Elevation = 'elevation';
    case Routing = 'routing';
    case Geocoding = 'geocoding';
}
