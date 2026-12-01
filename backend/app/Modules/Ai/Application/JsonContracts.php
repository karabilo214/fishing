<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application;

use App\Modules\Ai\Infrastructure\JsonSchema\ContractSchemas;
use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiContractDirection;
use App\Shared\Contracts\Ai\AiContractViolation;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\AiTaskType;
use JsonException;
use Opis\JsonSchema\Parsers\SchemaParser;
use Opis\JsonSchema\Schema;
use Opis\JsonSchema\SchemaLoader;
use Opis\JsonSchema\Validator;
use stdClass;

/** Exact-version structural gate, deliberately separate from the semantic gate (roadmap 3.1.4). */
final class JsonContracts implements AiJsonContracts
{
    /** @var array<string, Schema> */
    private array $compiled = [];
    private readonly Validator $validator;

    public function __construct(private readonly ContractSchemas $schemas)
    {
        $parser = new SchemaParser(options: [
            'allowFilters' => false, 'allowMappers' => false, 'allowTemplates' => false,
            'allowGlobals' => false, 'allowDefaults' => false, 'allowSlots' => false,
            'allowKeywordValidators' => false, 'allowPragmas' => false, 'allowDataKeyword' => false,
        ]);
        // No resolver: references stay inside pinned documents. No network or arbitrary file loads.
        $this->validator = new Validator(new SchemaLoader($parser, null));
    }

    public function schema(AiTaskType $task, AiContractDirection $direction, string $version): string
    {
        return $this->schemas->read($task, $direction, $version);
    }

    public function input(AiTaskConfiguration $configuration, string $json): stdClass
    {
        return $this->validate($configuration->task, AiContractDirection::Input, $configuration->inputContractVersion, $json);
    }

    public function output(AiTaskConfiguration $configuration, string $json): stdClass
    {
        return $this->validate($configuration->task, AiContractDirection::Output, $configuration->outputContractVersion, $json);
    }

    private function validate(AiTaskType $task, AiContractDirection $direction, string $version, string $json): stdClass
    {
        $key = $task->value . ':' . $direction->value . ':' . $version;
        if (! isset($this->compiled[$key])) {
            $document = json_decode($this->schema($task, $direction, $version), flags: JSON_THROW_ON_ERROR);
            if (! $document instanceof stdClass) {
                throw new AiConfigurationUnavailable();
            }
            $this->compiled[$key] = $this->validator->loader()->loadObjectSchema($document);
        }
        $schema = $this->compiled[$key];
        if (strlen($json) > 2_000_000) {
            throw new AiContractViolation($direction);
        }
        try {
            $data = json_decode($json, false, 64, JSON_THROW_ON_ERROR);
            // PHP may decode an overflowing JSON exponent as INF; never accept non-finite data.
            json_encode($data, JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            throw new AiContractViolation($direction);
        }
        if (! $data instanceof stdClass || $this->validator->schemaValidation($data, $schema) !== null) {
            throw new AiContractViolation($direction);
        }
        return $data;
    }
}
