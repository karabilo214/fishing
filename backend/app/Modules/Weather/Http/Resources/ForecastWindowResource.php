<?php

declare(strict_types=1);

namespace App\Modules\Weather\Http\Resources;

use App\Shared\Contracts\Weather\ForecastWindowResult;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;
use stdClass;

/** @mixin ForecastWindowResult */
final class ForecastWindowResource extends JsonResource
{
    /**
     * Stable forecast-window/v1. Empty dates are compressed; samples do not imply continuous coverage.
     * @return array{schema_version:'forecast-window/v1',location:array{latitude:float,longitude:float,precision_deg:float},requested_period:array{start_at:string,end_at:string,timezone:string},collected_at:string,availability:'has_samples'|'no_samples',horizon:array{first_sample_at:string|null,last_sample_at:string|null},providers:list<array{id:string,issued_at:string,expires_at:string|null,licence:string,attribution:string,first_sample_at:string|null,last_sample_at:string|null,cadence_seconds:list<int>}>,hours:list<array{time:string,local_time:string,kind:string,air_temperature_k:float|null,sea_level_pressure_pa:float|null,wind_speed_m_s:float|null,wind_gust_m_s:float|null,wind_direction_deg:float|null,relative_humidity:float|null,cloud_cover:float|null,precipitation_next_hour_m:float|null,thunder_probability:float|null,symbol:string|null,sources:list<string>,spread:stdClass}>,days:list<array{local_date:string,day_start_at:string,day_end_at:string,window_start_at:string,window_end_at:string,availability:'has_samples',sample_indices:list<int>}>,missing_date_ranges:list<array{local_start_date:string,local_end_exclusive_date:string,start_at:string,end_at:string,availability:'no_samples'}>}
     */
    public function toArray(Request $request): array
    {
        /** @var ForecastWindowResult $window */
        $window = $this->resource;

        return $window->payload;
    }
}
