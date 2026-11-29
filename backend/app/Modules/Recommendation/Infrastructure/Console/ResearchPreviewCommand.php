<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Infrastructure\Console;

use App\Modules\Recommendation\Domain\BiteIndex\ResearchCandidateEvaluator;
use App\Modules\Recommendation\Infrastructure\BiteIndex\ResearchCandidatePackLoader;
use App\Modules\Recommendation\Infrastructure\BiteIndex\ResearchJson;
use Illuminate\Console\Command;
use InvalidArgumentException;
use JsonException;

final class ResearchPreviewCommand extends Command
{
    protected $signature = 'bite:research-preview {pack} {registry} {candidate} {facts} {--sha256=} {--gain=} {--baseline=}';

    protected $description = 'Evaluate one verified inactive research candidate from local JSON files';

    public function handle(ResearchCandidatePackLoader $loader, ResearchCandidateEvaluator $evaluator): int
    {
        try {
            $pin = $this->option('sha256');
            if (! is_string($pin)) {
                throw new InvalidArgumentException('Trusted package checksum required.');
            }
            $pack = $loader->load($this->localJson($this->argument('pack')), $this->localJson($this->argument('registry')), $pin);
            $candidate = $this->argument('candidate');
            $facts = [];
            foreach (ResearchJson::decode($this->localJson($this->argument('facts')))->fields() as $field => $value) {
                $facts[$field] = $value === null ? null : ResearchJson::scalar($value);
            }
            $gain = $this->numericOption('gain');
            if ($gain === null) {
                throw new InvalidArgumentException('Explicit scenario gain required.');
            }
            $result = $evaluator->evaluate($pack->candidate($candidate), $facts, $gain, $this->numericOption('baseline'))->toArray();
            $result['provenance'] = ['pack_version' => $pack->version, 'registry_version' => $pack->registryVersion, 'pack_sha256' => $pack->packSha256, 'registry_sha256' => $pack->registrySha256];
            $this->output->writeln(json_encode($result, JSON_THROW_ON_ERROR | JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES));

            return self::SUCCESS;
        } catch (InvalidArgumentException|JsonException) {
            $this->components->error('Research package or input validation failed.');

            return self::FAILURE;
        }
    }

    private function localJson(mixed $path): string
    {
        if (! is_string($path) || str_contains($path, '://') || ! str_ends_with($path, '.json') || ! is_file($path) || ! is_readable($path)) {
            throw new InvalidArgumentException('Readable local JSON file required.');
        }
        $content = file_get_contents($path, false, null, 0, 1048577);
        if ($content === false || strlen($content) > 1048576) {
            throw new InvalidArgumentException('Research input size invalid.');
        }

        return $content;
    }

    private function numericOption(string $name): ?float
    {
        $value = $this->option($name);
        if ($value === null) {
            return null;
        }
        if (! is_string($value) || ! is_numeric($value) || ! is_finite((float) $value)) {
            throw new InvalidArgumentException('Finite numeric option required.');
        }

        return (float) $value;
    }
}
