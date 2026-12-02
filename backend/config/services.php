<?php

declare(strict_types=1);

return [

    /*
    |--------------------------------------------------------------------------
    | Third Party Services
    |--------------------------------------------------------------------------
    |
    | This file is for storing the credentials for third party services such
    | as Resend, Postmark, AWS, and more. This file provides the de facto
    | location for this type of information, allowing packages to have
    | a conventional file to locate the various service credentials.
    |
    */

    // MET Norway Locationforecast: the terms must be accepted by a person in authority before
    // the identifying User-Agent (product name and contact) is configured. Empty = disabled.
    'met_norway' => [
        'user_agent' => env('MET_NORWAY_USER_AGENT'),
    ],

    // FMI open data (CC BY 4.0, no key); the provider registry can also switch it off.
    'fmi_open_data' => [
        'enabled' => (bool) env('FMI_OPEN_DATA_ENABLED', true),
    ],

    // Server key of Google Maps Platform (Routes API), restricted to the server's IP address.
    'google_maps' => [
        'server_key' => env('GOOGLE_MAPS_SERVER_KEY', env('GOOGLE_WEB_API_KEY')),
    ],

    // Empty key and a disabled registry entry keep Geoapify inactive.
    'geoapify' => [
        'mode' => env('GEOAPIFY_MODE', 'authority'),
        // Operator-configured HTTPS origin only, without path, query or credentials.
        'proxy_base_url' => env('GEOAPIFY_PROXY_BASE_URL'),
        'api_key' => env('GEOAPIFY_API_KEY'),
    ],

    'postmark' => [
        'key' => env('POSTMARK_API_KEY'),
    ],

    'resend' => [
        'key' => env('RESEND_API_KEY'),
    ],

    'ses' => [
        'key' => env('AWS_ACCESS_KEY_ID'),
        'secret' => env('AWS_SECRET_ACCESS_KEY'),
        'region' => env('AWS_DEFAULT_REGION', 'us-east-1'),
    ],

    'slack' => [
        'notifications' => [
            'bot_user_oauth_token' => env('SLACK_BOT_USER_OAUTH_TOKEN'),
            'channel' => env('SLACK_BOT_USER_DEFAULT_CHANNEL'),
        ],
    ],


    // Google Sign-In (ADR-0004): ID tokens must be issued for the Web OAuth client
    // (the app passes it as serverClientId). Only the client ID is needed, never the secret.
    'google' => [
        'client_ids' => array_filter([(string) env('GOOGLE_WEB_OAUTH_CLIENT_ID', '')]),
        // Android OAuth clients (one per signing key: debug, upload, Play App Signing), comma separated.
        // The token's "azp" (authorised party) must be one of them.
        'android_client_ids' => array_filter(array_map(trim(...), explode(',', (string) env('GOOGLE_ANDROID_CLIENT_ID', '')))),
    ],


    // Android application id; also used to verify Google Play purchases (phase 9).
    'google_play' => [
        'package_name' => env('ANDROID_PACKAGE_NAME', 'com.fishtactix.app'),
    ],

];
