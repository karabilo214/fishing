<?php

declare(strict_types=1);

namespace App\Modules\PhotoAnalysis\Application;

use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiGeneration;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\Media\PrivateAiPhotos;
use App\Shared\Contracts\Operations\ConfidentialOperation;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\QuotaResultAccounting;
use App\Shared\Contracts\Quota\QuotaCharge;
use Illuminate\Contracts\Config\Repository;
use Illuminate\Contracts\Encryption\DecryptException;
use Illuminate\Contracts\Encryption\Encrypter;
use Illuminate\Database\ConnectionInterface;
use JsonException;

final readonly class PhotoAnalysisHandler implements QuotaResultAccounting, ConfidentialOperation
{
    public const string TYPE = 'ai.photo_analysis';
    public const string GRID = 'frame-grid-3x3/v1';
    public const string INPUT_CONTRACT = 'ai-place-photo-analysis-input/v1';
    public const string OUTPUT_CONTRACT = 'ai-place-photo-analysis-output/v1';
    public const string CASTING_INPUT_CONTRACT = 'ai-place-photo-analysis-input/v2';
    public const string COVERAGE_INPUT_CONTRACT = 'ai-place-photo-analysis-input/v3';
    public const string CASTING_OUTPUT_CONTRACT = 'ai-place-photo-analysis-output/v2';

    public static function outputContract(string $input): string
    {
        return match ($input) {
            self::INPUT_CONTRACT => self::OUTPUT_CONTRACT,
            self::CASTING_INPUT_CONTRACT, self::COVERAGE_INPUT_CONTRACT => self::CASTING_OUTPUT_CONTRACT,
            default => throw new AiUnavailable(),
        };
    }

    public function __construct(
        private \App\Shared\Contracts\Recommendation\RecommendationFeedbackTargets $feedback,
        private AiGeneration $generation,
        private AiTaskRegistry $registry,
        private AiAnswerValidation $validation,
        private PrivateAiPhotos $photos,
        private Repository $config,
        private ConnectionInterface $db,
        private Encrypter $encryption,
    ) {}

    public function type(): string
    {
        return self::TYPE;
    }

    public function queue(): string
    {
        return 'ai';
    }

    public function quotaCharge(OperationContext $context): QuotaCharge
    {
        return new QuotaCharge(self::TYPE, 1);
    }

    public function handle(OperationContext $context): array
    {
        if ($this->config->get('photo_analysis.enabled') !== true) {
            throw new AiUnavailable();
        }
        $this->requireSource($context);
        $generated = $this->generation->generate(AiTaskType::PhotoAnalysis, $context, $this->input($context));
        $this->db->table('photo_analysis_inputs')->where('operation_id', $context->operationId)
            ->where('user_id', $context->userId)->update(['generated' => true]);

        return ['task_version' => $generated->taskVersion, 'answer' => $generated->answer->json()];
    }

    public function validateResult(OperationContext $context, array $result): array
    {
        $this->requireSource($context);
        $version = $result['task_version'] ?? null;
        $answer = $result['answer'] ?? null;
        if (! is_string($version) || ! is_string($answer)) {
            throw new AiUnavailable();
        }
        $configuration = $this->registry->resolve(AiTaskType::PhotoAnalysis, $version);
        $inputContract = $context->payload['input_contract'] ?? self::INPUT_CONTRACT;
        if (! is_string($inputContract) || $configuration->inputContractVersion !== $inputContract
            || $configuration->outputContractVersion !== self::outputContract($inputContract)) {
            throw new AiUnavailable();
        }
        $checked = $this->validation->validate($configuration, $context, $this->input($context), $answer);

        return [
            'feedback_ids' => $this->feedback->register($context->userId, $checked, $version),
            'analysis' => json_decode($checked->json(), true, flags: JSON_THROW_ON_ERROR),
            'task_version' => $version,
            'checked_at' => $checked->checkedAt,
            'warnings' => $checked->warnings,
            'quota_units' => 1,
            'media_id' => $context->payload['media_id'],
            'source_sha256' => $context->payload['source_sha256'],
            'grid' => self::GRID,
        ];
    }

    public function consumesQuota(OperationContext $context, array $result): bool
    {
        return ($result['quota_units'] ?? null) === 1;
    }

    public function deliver(OperationContext $context, array $result): array
    {
        if (! is_array($result['analysis'] ?? null)) {
            throw new AiUnavailable();
        }

        $result = $this->validateResult($context, [
            'task_version' => $result['task_version'] ?? null,
            'answer' => json_encode($result['analysis'], JSON_THROW_ON_ERROR),
        ]);
        if (in_array($context->payload['input_contract'] ?? null, [self::CASTING_INPUT_CONTRACT, self::COVERAGE_INPUT_CONTRACT], true)
            && ($context->payload['casting_sha256'] ?? null) === null) {
            /** @var array<string, mixed> $analysis */
            $analysis = $result['analysis'];
            $analysis['schema_version'] = self::OUTPUT_CONTRACT;
            unset($analysis['selected_casting_candidate']);
            $result['analysis'] = $analysis;
        }

        return $result;
    }

    private function input(OperationContext $context): string
    {
        $cipher = $this->db->table('photo_analysis_inputs')->where('operation_id', $context->operationId)
            ->where('user_id', $context->userId)->value('input_ciphertext');
        if (! is_string($cipher)) {
            throw new AiUnavailable();
        }
        try {
            $input = $this->encryption->decrypt($cipher, false);
            $decoded = is_string($input) ? json_decode($input, true, flags: JSON_THROW_ON_ERROR) : null;
        } catch (DecryptException|JsonException) {
            throw new AiUnavailable();
        }
        $facts = is_array($decoded) ? ($decoded['facts'] ?? null) : null;
        $photos = is_array($decoded) ? ($decoded['photos'] ?? null) : null;
        $photo = is_array($photos) ? ($photos[0] ?? null) : null;
        if (! is_string($input) || ! is_array($decoded)
            || ! is_array($facts) || ! is_array($photo)
            || ($decoded['schema_version'] ?? null) !== ($context->payload['input_contract'] ?? self::INPUT_CONTRACT)
            || ($decoded['task_type'] ?? null) !== AiTaskType::PhotoAnalysis->value
            || ($decoded['grid'] ?? null) !== self::GRID
            || ($decoded['language'] ?? null) !== ($context->payload['language'] ?? null)
            || ($facts['waterbody_id'] ?? null) !== ($context->payload['waterbody_id'] ?? null)
            || ($photo['id'] ?? null) !== ($context->payload['media_id'] ?? null)
            || ($photo['sha256'] ?? null) !== ($context->payload['source_sha256'] ?? null)) {
            throw new AiUnavailable();
        }

        return $input;
    }

    private function requireSource(OperationContext $context): void
    {
        $media = $context->payload['media_id'] ?? null;
        $sha = $context->payload['source_sha256'] ?? null;
        if (! is_string($media) || ! is_string($sha)) {
            throw new AiUnavailable();
        }
        $projection = $this->photos->project($context->userId, $media, $sha);
        if ($projection->sha256 !== ($context->payload['projection_sha256'] ?? null)
            || $projection->revision !== ($context->payload['projection_revision'] ?? null)) {
            throw new AiUnavailable();
        }
    }
}
