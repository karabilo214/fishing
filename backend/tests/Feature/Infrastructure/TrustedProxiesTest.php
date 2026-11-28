<?php

declare(strict_types=1);

use App\Providers\AppServiceProvider;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Route;

it('takes the client IP from a trusted proxy', function (): void {
    config(['api.trusted_proxies' => ['10.0.0.0/8']]);
    (new AppServiceProvider($this->app))->boot();
    Route::middleware('api')->get('api/v1/_test/ip', fn(Request $r) => ['ip' => $r->ip(), 'secure' => $r->isSecure()]);

    $this->getJson('/api/v1/_test/ip', ['X-Forwarded-For' => '203.0.113.7', 'X-Forwarded-Proto' => 'https'], )
        ->assertJson(['ip' => '127.0.0.1']); // the test client is not in 10.0.0.0/8

    $this->withServerVariables(['REMOTE_ADDR' => '10.1.2.3'])
        ->getJson('/api/v1/_test/ip', ['X-Forwarded-For' => '203.0.113.7', 'X-Forwarded-Proto' => 'https'])
        ->assertJson(['ip' => '203.0.113.7', 'secure' => true]);
});
