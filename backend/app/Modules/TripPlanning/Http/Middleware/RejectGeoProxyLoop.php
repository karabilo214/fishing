<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Http\Middleware;

use App\Modules\TripPlanning\Infrastructure\Proxy\GeoAuthority;
use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

final class RejectGeoProxyLoop
{
    /** @param Closure(Request):Response $next */
    public function handle(Request $request, Closure $next): Response
    {
        if (config('services.geoapify.mode', 'authority') === 'proxy' && $request->hasHeader('X-FishTactix-Geo-Hop')) {
            throw GeoAuthority::unavailable();
        }
        return $next($request);
    }
}
