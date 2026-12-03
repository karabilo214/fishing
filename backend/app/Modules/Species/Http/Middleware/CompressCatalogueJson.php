<?php

declare(strict_types=1);

namespace App\Modules\Species\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/** Public catalogue JSON only; never installed on private or provider-facing routes. */
final class CompressCatalogueJson
{
    public const int MIN_BYTES = 1024;
    /** @param Closure(Request): Response $next */
    public function handle(Request $request, Closure $next): Response
    {
        $response = $next($request);
        if (!$response->isSuccessful() || !str_starts_with(strtolower($response->headers->get('Content-Type') ?? ''), 'application/json')) {
            return $response;
        }
        /** @var list<string> $vary */
        $vary = $response->getVary();
        if (!in_array('*', $vary, true) && !in_array('accept-encoding', array_map(strtolower(...), $vary), true)) {
            $vary[] = 'Accept-Encoding';
        }
        $response->setVary($vary);
        $response->headers->set('Cache-Control', 'public, max-age=0, must-revalidate');
        $content = $response->getContent();
        if ($request->isMethod('HEAD') || $content === false || strlen($content) < self::MIN_BYTES || $response->headers->has('Content-Encoding') || !$this->gzip($request->header('Accept-Encoding', ''))) {
            return $response;
        }
        $compressed = gzencode($content, 6);
        if ($compressed === false) {
            return $response;
        }
        $response->setContent($compressed);
        $response->headers->set('Content-Encoding', 'gzip');
        $response->headers->set('Content-Length', (string) strlen($compressed));
        $etag = $response->getEtag();
        if ($etag !== null && !str_starts_with($etag, 'W/')) {
            $response->setEtag($etag, true);
        }
        return $response;
    }
    private function gzip(string $header): bool
    {
        $qualities = [];
        foreach (explode(',', $header) as $item) {
            $parts = explode(';', trim(strtolower($item)));
            $name = trim(array_shift($parts));
            if (!in_array($name, ['gzip','*'], true)) {
                continue;
            }
            $quality = 1.0;
            foreach ($parts as $part) {
                if (preg_match('/^\s*q\s*=\s*(0(?:\.\d{0,3})?|1(?:\.0{0,3})?)\s*$/D', $part, $matches) !== 1) {
                    $quality = 0.0;
                    break;
                }
                $quality = (float) $matches[1];
            }
            $qualities[$name] = $quality;
        }
        return ($qualities['gzip'] ?? $qualities['*'] ?? 0.0) > 0.0;
    }
}
