<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use RuntimeException;

final class WeatherUnavailable extends RuntimeException {}
