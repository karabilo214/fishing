<?php

declare(strict_types=1);

namespace App\Shared\Exceptions;

/**
 * Stable machine-readable error codes returned in the "code" member of problem details.
 *
 * Clients localise messages by code, so values must never change once released.
 * Module-specific codes are declared in the module and prefixed with the module name.
 */
enum ErrorCode: string
{
    case BadRequest = 'bad_request';
    case Unauthenticated = 'unauthenticated';
    case Forbidden = 'forbidden';
    case NotFound = 'not_found';
    case MethodNotAllowed = 'method_not_allowed';
    case Conflict = 'conflict';
    case CsrfTokenMismatch = 'csrf_token_mismatch';
    case ValidationFailed = 'validation_failed';
    case TooManyRequests = 'too_many_requests';
    case InternalError = 'internal_error';
    case ServiceUnavailable = 'service_unavailable';
    case MediaChecksumMismatch = 'media_checksum_mismatch';
    case MediaStorageQuotaExceeded = 'media_storage_quota_exceeded';

    case GeoAuthorityUnavailable = 'geo_authority_unavailable';

    case IdempotencyKeyRequired = 'idempotency_key_required';
    case IdempotencyKeyInvalid = 'idempotency_key_invalid';
    case IdempotencyKeyReused = 'idempotency_key_reused';
    case IdempotencyKeyInFlight = 'idempotency_key_in_flight';

    public function status(): int
    {
        return match ($this) {
            self::BadRequest, self::IdempotencyKeyRequired, self::IdempotencyKeyInvalid => 400,
            self::Unauthenticated => 401,
            self::Forbidden => 403,
            self::NotFound => 404,
            self::MethodNotAllowed => 405,
            self::Conflict, self::IdempotencyKeyInFlight, self::MediaStorageQuotaExceeded => 409,
            self::CsrfTokenMismatch => 419,
            self::ValidationFailed, self::IdempotencyKeyReused, self::MediaChecksumMismatch => 422,
            self::TooManyRequests => 429,
            self::InternalError => 500,
            self::ServiceUnavailable, self::GeoAuthorityUnavailable => 503,
        };
    }

    /**
     * Short, human-readable summary in English (RFC 9457 "title"). Not shown to end users as is.
     */
    public function title(): string
    {
        return match ($this) {
            self::BadRequest => 'Bad request',
            self::Unauthenticated => 'Authentication required',
            self::Forbidden => 'Access denied',
            self::NotFound => 'Resource not found',
            self::MethodNotAllowed => 'Method not allowed',
            self::Conflict => 'Conflict',
            self::MediaChecksumMismatch => 'Media checksum mismatch',
            self::MediaStorageQuotaExceeded => 'Media storage quota exceeded',
            self::CsrfTokenMismatch => 'CSRF token mismatch, reload and try again',
            self::ValidationFailed => 'Validation failed',
            self::TooManyRequests => 'Too many requests',
            self::InternalError => 'Internal server error',
            self::ServiceUnavailable => 'Service unavailable',
            self::GeoAuthorityUnavailable => 'Geo data authority is unavailable',
            self::IdempotencyKeyRequired => 'Idempotency-Key header is required',
            self::IdempotencyKeyInvalid => 'Idempotency-Key header is invalid',
            self::IdempotencyKeyReused => 'Idempotency-Key was already used with a different request',
            self::IdempotencyKeyInFlight => 'A request with this Idempotency-Key is still being processed',
        };
    }
}
