<?php

declare(strict_types=1);

use App\Modules\Recommendation\Domain\BiteIndex\ResearchCandidateEvaluator;
use App\Modules\Recommendation\Infrastructure\BiteIndex\ResearchCandidatePackLoader;
use Tests\Support\ResearchPackageFixture;

it('loads a pinned inactive package and evaluates its typed candidate', function (): void {
    $documents = ResearchPackageFixture::encode(ResearchPackageFixture::data());
    $pack = (new ResearchCandidatePackLoader())->load($documents['pack'], $documents['registry'], $documents['pin']);
    $result = (new ResearchCandidateEvaluator())->evaluate($pack->candidate('synthetic-density'), [...ResearchPackageFixture::scope(), 'density_per_m2' => 2], 5)->toArray();

    expect($pack->packSha256)->toBe($documents['pin'])
        ->and($pack->registrySha256)->toBe(hash('sha256', $documents['registry']))
        ->and($result['status'])->toBe('applicable_in_sandbox')
        ->and($result['index'])->toBeNull()
        ->and($result['preview_interval'])->toBeNull()
        ->and($result['source_refs'][0]['report_sha256'])->toBe(str_repeat('a', 64));
});

it('rejects a changed package using the original independent pin', function (): void {
    $documents = ResearchPackageFixture::encode(ResearchPackageFixture::data());
    (new ResearchCandidatePackLoader())->load($documents['pack'] . ' ', $documents['registry'], $documents['pin']);
})->throws(InvalidArgumentException::class, 'checksum mismatch');

it('rejects changed registry bytes despite a valid package pin', function (): void {
    $documents = ResearchPackageFixture::encode(ResearchPackageFixture::data());
    (new ResearchCandidatePackLoader())->load($documents['pack'], $documents['registry'] . ' ', $documents['pin']);
})->throws(InvalidArgumentException::class, 'revision mismatch');

it('rejects malformed or inconsistent trusted exports', function (string $mutation): void {
    $data = ResearchPackageFixture::data();
    match ($mutation) {
        'active pack' => $data['pack']['eligible_for_index'] = true,
        'active rule' => $data['pack']['rules'][0]['eligible_for_index'] = true,
        'numeric delta' => $data['pack']['rules'][0]['index_delta'] = 5,
        'non candidate' => $data['registry']['entries'][0]['disposition'] = 'transfer_not_supported',
        'wrong species' => $data['pack']['rules'][0]['conditions'][0]['value'] = '00000000-0000-0000-0000-000000000001',
        'bad source hash' => $data['registry']['sources']['study.json']['report_sha256'] = 'unknown',
        'duplicate rule' => $data['pack']['rules'][] = $data['pack']['rules'][0],
        'duplicate entry' => $data['registry']['entries'][] = $data['registry']['entries'][0],
        'wrong units' => $data['pack']['rules'][0]['signal']['unit'] = 'kg',
        'numeric string' => $data['pack']['rules'][0]['signal']['coefficient'] = '0.5',
        'empty scope' => $data['pack']['rules'][0]['conditions'] = [],
        'reversed bounds' => $data['pack']['rules'][0]['signal']['range'] = [2, 1],
        'missing source' => $data['registry']['entries'][0]['evidence'][0]['artifact'] = 'absent.json',
        'wrong version' => $data['pack']['registry_version'] = '0.2.0',
        'wrong direction' => $data['pack']['rules'][0]['signal']['coefficient'] = -0.5,
    };
    $documents = ResearchPackageFixture::encode($data);
    (new ResearchCandidatePackLoader())->load($documents['pack'], $documents['registry'], $documents['pin']);
})->with(['active pack', 'active rule', 'numeric delta', 'non candidate', 'wrong species', 'bad source hash', 'duplicate rule', 'duplicate entry', 'wrong units', 'numeric string', 'empty scope', 'reversed bounds', 'missing source', 'wrong version', 'wrong direction'])->throws(InvalidArgumentException::class);

it('rejects a package exceeding the parsing size limit', function (): void {
    $documents = ResearchPackageFixture::encode(ResearchPackageFixture::data());
    $large = str_repeat(' ', 1048577) . $documents['pack'];
    (new ResearchCandidatePackLoader())->load($large, $documents['registry'], hash('sha256', $large));
})->throws(InvalidArgumentException::class, 'size limit');

it('rejects pinned JSON that is not an object', function (string $json): void {
    $documents = ResearchPackageFixture::encode(ResearchPackageFixture::data());
    (new ResearchCandidatePackLoader())->load($json, $documents['registry'], hash('sha256', $json));
})->with(['null', '[]'])->throws(InvalidArgumentException::class);

it('rejects malformed JSON even if its bytes have the expected checksum', function (): void {
    $documents = ResearchPackageFixture::encode(ResearchPackageFixture::data());
    (new ResearchCandidatePackLoader())->load('{', $documents['registry'], hash('sha256', '{'));
})->throws(JsonException::class);
