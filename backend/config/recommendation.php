<?php

declare(strict_types=1);

return [
    // Explicit operator activation after model evaluation, routes, keys, quota and budgets are configured.
    'generation_enabled' => false,
    'ranking_enabled' => false,
    /*
    | Verified Statistical Discovery package used for the bite activity index (ADR-0011,
    | ADR-0013). The SHA-256 is the operator's independent pin; a package whose bytes do not
    | match it is refused. Without a configured package the index reports `no_package`.
    */
    'discovery_package' => [
        'path' => env('BITE_INDEX_PACKAGE_PATH'),
        'sha256' => env('BITE_INDEX_PACKAGE_SHA256'),
    ],
];
