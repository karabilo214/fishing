<?php

declare(strict_types=1);

use App\Shared\Contracts\Ai\AiReportedCost;
use App\Shared\Contracts\Ai\AiUsageReport;
use App\Shared\Contracts\Ai\AiUsageUnit;

it('keeps reported decimals exact and explicit zero different from unknown', function (): void {
    expect((new AiReportedCost('0.000000000000000000000001', 'USD'))->amount)->toBe('0.000000000000000000000001')
        ->and((new AiReportedCost('10.2300', 'EUR'))->amount)->toBe('10.23')
        ->and((new AiReportedCost('0.000', 'USD'))->amount)->toBe('0')
        ->and((new AiUsageReport())->cost)->toBeNull()
        ->and((new AiUsageReport([new AiUsageUnit('input_tokens', 0, 'token')]))->units[0]->quantity)->toBe(0);
});

it('rejects nondecimal, negative, overflowing and invalid currency costs', function (string $amount, string $currency): void {
    expect(fn() => new AiReportedCost($amount, $currency))->toThrow(InvalidArgumentException::class);
})->with([['-1', 'USD'], ['1e-6', 'USD'], ['.1', 'USD'], ['01', 'USD'], ['1.2', 'usd'], ['1', 'US'],
    ['1000000000000000000000000', 'USD'], ['0.0000000000000000000000001', 'USD']]);

it('rejects duplicate or malformed usage meters instead of double counting', function (): void {
    expect(fn() => new AiUsageReport([new AiUsageUnit('input_tokens', 1, 'token'), new AiUsageUnit('input_tokens', 2, 'token')]))->toThrow(InvalidArgumentException::class);
    expect(fn() => new AiUsageUnit('negative', -1, 'token'))->toThrow(InvalidArgumentException::class);
    expect(fn() => new AiUsageUnit('has spaces', 1, 'token'))->toThrow(InvalidArgumentException::class);
    expect(fn() => new AiUsageReport(['email' => 'not usage']))->toThrow(InvalidArgumentException::class);
    expect(fn() => new AiUsageReport([new stdClass()]))->toThrow(InvalidArgumentException::class);
});
