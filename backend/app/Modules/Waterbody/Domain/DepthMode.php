<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Domain;

/**
 * What the app may show about the depths of a waterbody (spec §3, roadmap 2.3.5).
 *
 * - A: measured detailed bathymetry (depth zones/contours from surveys) — map layer and analysis;
 * - B: no measured map, but an overall depth from a reported source — general figures only;
 * - C: nothing measured — ordinary map; a modelled estimate may be shown only labelled as such,
 *   never as a depth layer, channel or drop-off.
 */
enum DepthMode: string
{
    case Detailed = 'A';
    case General = 'B';
    case MapOnly = 'C';

    public static function determine(bool $hasMeasuredZones, ?string $meanDepthStatus): self
    {
        return match (true) {
            $hasMeasuredZones => self::Detailed,
            $meanDepthStatus === 'reported' => self::General,
            default => self::MapOnly,
        };
    }
}
