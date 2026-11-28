<?php

declare(strict_types=1);

use App\Modules\User\Domain\PublicId;

it('generates ids from the unambiguous alphabet', function (): void {
    foreach (range(1, 200) as $i) {
        expect(PublicId::generate())->toMatch('/^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{6}$/');
    }
});

it('normalises user input', function (string $input, ?string $expected): void {
    expect(PublicId::normalise($input))->toBe($expected);
})->with([
    ['#k7q2mz', 'K7Q2MZ'],
    [' K7Q2MZ ', 'K7Q2MZ'],
    ['K7Q2M', null],
    ['K7Q2M0', null],
    ['K7Q2MI', null],
]);
