<?php

declare(strict_types=1);

namespace App\Modules\Weather\Infrastructure\Console;

use App\Modules\Weather\Application\WeatherAlerts;
use Carbon\CarbonImmutable;
use Illuminate\Console\Command;

final class RefreshWeatherAlertsCommand extends Command
{
    protected $signature = 'weather-alerts:refresh';

    protected $description = 'Replace the stored official weather warnings with what each feed has in effect now';

    public function handle(WeatherAlerts $alerts): int
    {
        $result = $alerts->refresh(CarbonImmutable::now()->toDateTimeImmutable());
        foreach ($result as $provider => $outcome) {
            $this->components->twoColumnDetail($provider, (string) $outcome);
        }

        return in_array('failed', $result, true) ? self::FAILURE : self::SUCCESS;
    }
}
