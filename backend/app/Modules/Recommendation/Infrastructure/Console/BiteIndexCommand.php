<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Infrastructure\Console;

use App\Modules\Recommendation\Application\BiteIndexService;
use App\Modules\Recommendation\Infrastructure\BiteIndex\ResearchJson;
use Illuminate\Console\Command;
use InvalidArgumentException;
use JsonException;
use RuntimeException;

final class BiteIndexCommand extends Command
{
    protected $signature = 'bite:index {species : Scientific name} {facts : Local JSON file with country, method, month and factor values}';

    protected $description = 'Compute the bite activity index with the configured verified discovery package';

    public function handle(BiteIndexService $service): int
    {
        try {
            $path = $this->argument('facts');
            if (str_contains($path, '://') || ! str_ends_with($path, '.json') || ! is_file($path) || ! is_readable($path)) {
                throw new InvalidArgumentException('Readable local JSON file required.');
            }
            $content = file_get_contents($path, false, null, 0, 65537);
            if ($content === false || strlen($content) > 65536) {
                throw new InvalidArgumentException('Facts file size invalid.');
            }
            $facts = [];
            foreach (ResearchJson::decode($content)->fields() as $field => $value) {
                $facts[$field] = $value === null ? null : ResearchJson::scalar($value);
            }
            $species = $this->argument('species');
            if ($species === '') {
                throw new InvalidArgumentException('Species required.');
            }
            $this->output->writeln(json_encode($service->assess($species, $facts)->toArray(), JSON_THROW_ON_ERROR | JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES | JSON_PRESERVE_ZERO_FRACTION));

            return self::SUCCESS;
        } catch (InvalidArgumentException|JsonException|RuntimeException) {
            $this->components->error('Bite index package or facts validation failed.');

            return self::FAILURE;
        }
    }
}
