<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Http\Resources;

use App\Modules\TripPlanning\Domain\TripPreviewResult;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;
use stdClass;

/** @mixin TripPreviewResult */
final class TripPreviewResource extends JsonResource
{
    /** @return array{schema_version:string,road:array{status:string,duration_seconds:int|null,distance_m:float|null,provider:string|null,attribution:string|null,fetched_at:string|null,geometry?:array{type:'MultiLineString',coordinates:list<list<array{float,float}>>}|null,geometry_status?:'available'|'unavailable',geometry_reason?:string|null,usage?:array{credits:int|null,budget_policy:'soft_actual_cost'|'proxy',charge_status:'settled'|'conservative'|'unknown'}},arrival:array{status:string,basis:string|null,earliest_at:string|null,latest_exclusive_at:string|null,destination_local_start_date:string|null,destination_local_end_exclusive_date:string|null,reason:string|null},stay_forecast:array{status:string,window:array{schema_version:'forecast-window/v1',location:array{latitude:float,longitude:float,precision_deg:float},requested_period:array{start_at:string,end_at:string,timezone:string},collected_at:string,availability:'has_samples'|'no_samples',horizon:array{first_sample_at:string|null,last_sample_at:string|null},providers:list<array{id:string,issued_at:string,expires_at:string|null,licence:string,attribution:string,first_sample_at:string|null,last_sample_at:string|null,cadence_seconds:list<int>}>,hours:list<array{time:string,local_time:string,kind:string,air_temperature_k:float|null,sea_level_pressure_pa:float|null,wind_speed_m_s:float|null,wind_gust_m_s:float|null,wind_direction_deg:float|null,relative_humidity:float|null,cloud_cover:float|null,precipitation_next_hour_m:float|null,thunder_probability:float|null,symbol:string|null,sources:list<string>,spread:stdClass}>,days:list<array{local_date:string,day_start_at:string,day_end_at:string,window_start_at:string,window_end_at:string,availability:'has_samples',sample_indices:list<int>}>,missing_date_ranges:list<array{local_start_date:string,local_end_exclusive_date:string,start_at:string,end_at:string,availability:'no_samples'}>}|null,reason:string|null},after_arrival_forecast:array{status:string,window:array{schema_version:'forecast-window/v1',location:array{latitude:float,longitude:float,precision_deg:float},requested_period:array{start_at:string,end_at:string,timezone:string},collected_at:string,availability:'has_samples'|'no_samples',horizon:array{first_sample_at:string|null,last_sample_at:string|null},providers:list<array{id:string,issued_at:string,expires_at:string|null,licence:string,attribution:string,first_sample_at:string|null,last_sample_at:string|null,cadence_seconds:list<int>}>,hours:list<array{time:string,local_time:string,kind:string,air_temperature_k:float|null,sea_level_pressure_pa:float|null,wind_speed_m_s:float|null,wind_gust_m_s:float|null,wind_direction_deg:float|null,relative_humidity:float|null,cloud_cover:float|null,precipitation_next_hour_m:float|null,thunder_probability:float|null,symbol:string|null,sources:list<string>,spread:stdClass}>,days:list<array{local_date:string,day_start_at:string,day_end_at:string,window_start_at:string,window_end_at:string,availability:'has_samples',sample_indices:list<int>}>,missing_date_ranges:list<array{local_start_date:string,local_end_exclusive_date:string,start_at:string,end_at:string,availability:'no_samples'}>}|null,reason:string|null,uncertain_until_at:string|null}} */
    public function toArray(Request $request): array
    {
        /** @var TripPreviewResult $result */
        $result = $this->resource;

        return $result->payload;
    }
}
