<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Instructions;

use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiTaskType;

final readonly class PlacePhotoInstructions
{
    public const string VERSION = 'fishtactix/place-photo-analysis-v1-candidate';
    public const string SHA256 = '72e961e81a2a712df654537f671a1ddbb0ffc859ecdd8f6413c76f323e37704a';

    public function __construct(private string $file) {}

    public function read(): InstructionText
    {
        if (! is_file($this->file) || ! is_readable($this->file) || filesize($this->file) > 100_000) {
            throw new AiConfigurationUnavailable();
        }
        $body = file_get_contents($this->file, length: 100_001);
        if (! is_string($body) || ! hash_equals(self::SHA256, hash('sha256', $body))) {
            throw new AiConfigurationUnavailable();
        }
        return new InstructionText(AiTaskType::PhotoAnalysis, self::VERSION, $body, self::SHA256);
    }

    public function registryJson(): string
    {
        $text = $this->read();
        return json_encode(['schema_version' => 'ai-registry/v1', 'models' => [], 'tasks' => [], 'instructions' => [
            ['task_type' => $text->task->value, 'version' => $text->version, 'body' => $text->body],
        ]], JSON_THROW_ON_ERROR | JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES);
    }
}
