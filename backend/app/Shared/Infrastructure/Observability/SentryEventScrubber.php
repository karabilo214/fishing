<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Observability;

use Illuminate\Log\Context\Repository as ContextRepository;
use Sentry\Event;
use Throwable;

/**
 * Last line of defence before an event leaves for Sentry (Private by Default).
 *
 * Keeps only the request method, the URL without its query string and a short allow-list of
 * headers; drops cookies, bodies, environment and user data whatever the SDK collected.
 * Adds the request id, so an event can be matched with log lines and the X-Request-Id the
 * client saw.
 */
final class SentryEventScrubber
{
    /** Lower-case header names that never carry personal data or secrets. */
    private const array ALLOWED_HEADERS = [
        'accept',
        'accept-language',
        'content-type',
        'content-length',
        'user-agent',
        'x-request-id',
    ];

    public static function beforeSend(Event $event): Event
    {
        $event->setRequest(self::scrubRequest($event->getRequest()));
        // No user data at all, not even the account id.
        $event->setUser(null);

        $requestId = self::requestId();
        if ($requestId !== null) {
            $event->setTag('request_id', $requestId);
        }

        return $event;
    }

    /**
     * @param  array<string, mixed>  $request
     * @return array<string, mixed>
     */
    public static function scrubRequest(array $request): array
    {
        $clean = [];

        if (isset($request['method']) && is_string($request['method'])) {
            $clean['method'] = $request['method'];
        }

        if (isset($request['url']) && is_string($request['url'])) {
            $clean['url'] = strtok($request['url'], '?#') ?: $request['url'];
        }

        if (isset($request['headers']) && is_array($request['headers'])) {
            $headers = [];
            foreach ($request['headers'] as $name => $value) {
                if (is_string($name) && in_array(strtolower($name), self::ALLOWED_HEADERS, true)) {
                    $headers[$name] = $value;
                }
            }
            if ($headers !== []) {
                $clean['headers'] = $headers;
            }
        }

        return $clean;
    }

    private static function requestId(): ?string
    {
        try {
            $value = app(ContextRepository::class)->get('request_id');
        } catch (Throwable) {
            return null;
        }

        return is_string($value) ? $value : null;
    }
}
