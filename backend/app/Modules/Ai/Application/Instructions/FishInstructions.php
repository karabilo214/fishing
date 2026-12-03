<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Instructions;

use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiTaskType;

final readonly class FishInstructions
{
    public const string VERSION = 'fishtactix/fish-recognition-v1-candidate';
    public const string SHA256 = 'f159136988ef848fe3e6c51217ec9041f2901de107b71156f3359b3fae1ba825';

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
        return new InstructionText(AiTaskType::FishRecognition, self::VERSION, $body, self::SHA256);
    }

    public function registryJson(): string
    {
        $text = $this->read();
        return json_encode(['schema_version' => 'ai-registry/v1', 'models' => [], 'tasks' => [], 'instructions' => [
            ['task_type' => $text->task->value, 'version' => $text->version, 'body' => $text->body],
        ]], JSON_THROW_ON_ERROR | JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES);
    }
}
