<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\JsonSchema;

use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiContractDirection;
use App\Shared\Contracts\Ai\AiTaskType;
use stdClass;

/** Published schemas are local immutable artifacts; each new contract gets a new version. */
final readonly class ContractSchemas
{
    private const array SCHEMAS = [
        'ai-no-bite-input/v1' => ['input', 'ai-no-bite-input.v1.json', '476e950257c55c7a2aa4559844be2ad2fc683eff6a77404b93ee2e6f83bd5f0f'],
        'ai-daily-history-input/v1' => ['input', 'ai-daily-history-input.v1.json', 'a9b80a5c7f542a5ef37c4946561687a38f45ee713b774f0c94b088d861d81f3f'],
        'ai-daily-point-input/v1' => ['input', 'ai-daily-point-input.v1.json', '774af332ffc2e555f2476d66cf831ab886f603a5dfb51cbb3836bb4136c571b3'],
        'ai-place-photo-analysis-output/v1' => ['output', 'ai-place-photo-analysis-output.v1.json', '4e260be712cdaef67789136f77e1aa225e194210c77f5a7fdc5e97e0f8c4c059'],

        'ai-place-photo-analysis-input/v1' => ['input', 'ai-place-photo-analysis-input.v1.json', 'dd1830f6c718cbdbe99d1840581d7d4740f68b7103e0076bedfbb80d6b4ea556'],
        'ai-place-photo-analysis-input/v2' => ['input', 'ai-place-photo-analysis-input.v2.json', 'd70e085a35ee2f954b67f773d358466740fab09cb25ad9b88a2b4a9c8882951e'],
        'ai-place-photo-analysis-input/v3' => ['input', 'ai-place-photo-analysis-input.v3.json', '63608ac60231f8076d2f408ddbfd7ccb5df579549acadf0285a21567d427f8b5'],
        'ai-place-photo-analysis-input/v4' => ['input', 'ai-place-photo-analysis-input.v4.json', '5055160cb4019b9700c2988057dda74f7e836d2dfe1c5394bcb25f54109c573e'],
        'ai-place-photo-analysis-output/v2' => ['output', 'ai-place-photo-analysis-output.v2.json', 'c4945ab8db78725c43a55833b7089c97d79b0d833c23448b8465e3f6cfc08eb3'],
        'ai-place-photo-analysis-output/v3' => ['output', 'ai-place-photo-analysis-output.v3.json', 'b99d3c7ff6b3aeca703ae0fc0639930df6d8f06beaec7d5ae0089c5e319f0031'],
        'ai-place-photo-analysis-output/v4' => ['output', 'ai-place-photo-analysis-output.v4.json', '20eeec8df888c99b764f5652bb4416c5986fcf22e546886182f3973e9bd924c7'],
        'ai-place-photo-analysis-output/v5' => ['output', 'ai-place-photo-analysis-output.v5.json', 'f5329d3db97a00dd2cc9af23cf6286802140ecfd04e53391adf05043f091aed8'],

        'ai-fish-recognition-output/v1' => ['output', 'ai-fish-recognition-output.v1.json', '049203002726d834bee46e356ab3347b40dc2e27bb6b661ae655745501f96ef5'],
        'ai-fish-recognition-input/v1' => ['input', 'ai-fish-recognition-input.v1.json', 'c76efa940d07303dc8e21be6b9ab664420b4f3b153f83e889c0a5ab0369e7486'],
        'ai-tackle-recognition-input/v1' => ['input', 'ai-tackle-recognition-input.v1.json', 'b3486da79e0ecc936c22f3197101640d5c16dfc05e6c4f174c743da26f5f968b'],
        'ai-tackle-recognition-output/v1' => ['output', 'ai-tackle-recognition-output.v1.json', '2b7ad8430698fdddac17d9bfe89c4dc65dfab3159f987dca248a7c7272e01069'],
        'ai-ranking-input/v1' => ['input', 'ai-ranking-input.v1.json', '33e8b8ec9bf73220caf19fe96fa967723501f96e03f4aad43c7a350b4673f5e8'],
        'ai-ranking-output/v1' => ['output', 'ai-ranking-output.v1.json', '0e4dde6a37d158c13f3ab0ba48ccad4317f6e99e58ed7076f4b212a0d196db1b'],
        'ai-input/v1' => ['input', 'ai-input.v1.json', 'f22d2079bedc228b2e931fe073c2b4b2513804a2839e4ff9dab952e56b371b62'],
        'ai-output/v1' => ['output', 'ai-output.v1.json', 'b4d666c304b8ce07862453447d1f2310f095cf58e5ca1a46d4091b7b1c573cce'],
        'ai-output/v2' => ['output', 'ai-output.v2.json', '5b4a6f60762f8df6bb3dad484d479210764db4b5d5f0097bc0f52074f8ff2316'],
    ];

    public function __construct(private string $directory) {}

    /** @return list<string> */
    public function versions(AiTaskType $task, AiContractDirection $direction): array
    {
        $versions = [];
        foreach (array_keys(self::SCHEMAS) as $version) {
            try {
                $this->read($task, $direction, $version);
                $versions[] = $version;
            } catch (AiConfigurationUnavailable) {
                // Only currently readable pinned artifacts are advertised.
            }
        }
        return $versions;
    }

    public function read(AiTaskType $task, AiContractDirection $direction, string $version): string
    {
        if ($version === 'ai-no-bite-input/v1' && $task !== AiTaskType::NoBiteAnalysis) {
            throw new AiConfigurationUnavailable();
        }
        if (in_array($version, ['ai-daily-point-input/v1', 'ai-daily-history-input/v1'], true) && $task !== AiTaskType::DailyRecommendation) {
            throw new AiConfigurationUnavailable();
        }
        if (str_starts_with($version, 'ai-place-photo-analysis-') && $task !== AiTaskType::PhotoAnalysis) {
            throw new AiConfigurationUnavailable();
        }
        if (str_starts_with($version, 'ai-fish-recognition-') && $task !== AiTaskType::FishRecognition) {
            throw new AiConfigurationUnavailable();
        }
        if (str_starts_with($version, 'ai-tackle-recognition-') && $task !== AiTaskType::TackleRecognition) {
            throw new AiConfigurationUnavailable();
        }
        if (str_starts_with($version, 'ai-ranking-') && $task !== AiTaskType::WaterbodyAnalysis) {
            throw new AiConfigurationUnavailable();
        }
        $entry = self::SCHEMAS[$version] ?? null;
        if ($entry === null || $entry[0] !== $direction->value) {
            throw new AiConfigurationUnavailable();
        }
        $file = $this->directory . '/' . $entry[1];
        if (! is_file($file) || ! is_readable($file)) {
            throw new AiConfigurationUnavailable();
        }
        $json = file_get_contents($file);
        if ($json === false || ! hash_equals($entry[2], hash('sha256', $json))) {
            throw new AiConfigurationUnavailable();
        }
        // Only a pinned, known JSON artifact reaches this decoder.
        $schema = json_decode($json, flags: JSON_THROW_ON_ERROR);
        if (! $schema instanceof stdClass || ! ($schema->properties ?? null) instanceof stdClass || ! is_string($schema->{'$id'} ?? null)) {
            throw new AiConfigurationUnavailable();
        }
        $schema->properties->task_type = (object) ['const' => $task->value];
        $schema->{'$id'} .= ':' . $task->value;
        return json_encode($schema, JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES);
    }
}
