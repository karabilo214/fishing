<?php

declare(strict_types=1);

namespace Tests;

use Illuminate\Foundation\Testing\TestCase as BaseTestCase;
use Illuminate\Support\Facades\Http;
use Illuminate\Testing\TestResponse;
use Tests\Support\OpenApiContract;

abstract class TestCase extends BaseTestCase
{
    /** Tests never reach real external services: an unfaked request fails the test. */
    protected function setUp(): void
    {
        parent::setUp();
        Http::preventStrayRequests();
        // Like Redis in production: cached values are serialized, and objects are not
        // allowed back (cache.serializable_classes = false).
        config(['cache.stores.array.serialize' => true]);
        app('cache')->forgetDriver('array');
        app()->forgetInstance('cache.store');
    }

    /**
     * Every test request authenticates from scratch, as a real request does.
     * Without this the guard keeps the user resolved by a previous request of the same test,
     * and revoked or missing tokens would appear to still work.
     *
     * @param  array<mixed>  $parameters
     * @param  array<mixed>  $cookies
     * @param  array<mixed>  $files
     * @param  array<mixed>  $server
     * @param  string|null  $content
     */
    public function call($method, $uri, $parameters = [], $cookies = [], $files = [], $server = [], $content = null): TestResponse
    {
        $this->app?->make('auth')->forgetGuards();

        $response = parent::call($method, $uri, $parameters, $cookies, $files, $server, $content);
        $route = $this->app?->make('router')->current();
        if ($route !== null && str_starts_with($route->uri(), 'api/v1/') && ! str_starts_with($route->uri(), 'api/v1/_test/')) {
            OpenApiContract::assertResponse($response, $method, '/' . substr($route->uri(), strlen('api/v1/')));
        }

        return $response;
    }
}
