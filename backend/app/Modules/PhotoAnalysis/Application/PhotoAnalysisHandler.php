<?php

declare(strict_types=1);

namespace App\Modules\PhotoAnalysis\Application;

use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiGeneration;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\FishingHistory\ActiveFishingAdvice;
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
    public const string CONTEXT_INPUT_CONTRACT = 'ai-place-photo-analysis-input/v4';
    public const string CASTING_OUTPUT_CONTRACT = 'ai-place-photo-analysis-output/v2';
    public const string CONTEXT_OUTPUT_CONTRACT = 'ai-place-photo-analysis-output/v3';
    public const string POINT_REASONS_OUTPUT_CONTRACT = 'ai-place-photo-analysis-output/v4';
    public const string POINT_TACTICS_OUTPUT_CONTRACT = 'ai-place-photo-analysis-output/v5';

    public static function supportsOutput(string $input, string $output): bool
    {
        return match ($input) {
            self::INPUT_CONTRACT => $output === self::OUTPUT_CONTRACT,
            self::CASTING_INPUT_CONTRACT, self::COVERAGE_INPUT_CONTRACT => $output === self::CASTING_OUTPUT_CONTRACT,
            self::CONTEXT_INPUT_CONTRACT => in_array($output, [self::CONTEXT_OUTPUT_CONTRACT, self::POINT_REASONS_OUTPUT_CONTRACT, self::POINT_TACTICS_OUTPUT_CONTRACT], true),
            default => false,
        };
    }

    public function __construct(
        private \App\Shared\Contracts\Recommendation\RecommendationFeedbackTargets $feedback,
        private AiGeneration $generation,
        private AiTaskRegistry $registry,
        private AiAnswerValidation $validation,
        private PrivateAiPhotos $photos,
        private ActiveFishingAdvice $sessions,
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
            || ! self::supportsOutput($inputContract, $configuration->outputContractVersion)) {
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
        /** @var array<string, mixed> $analysis */
        $analysis = $result['analysis'];
        $contract = $context->payload['input_contract'] ?? null;
        if ($contract === self::CONTEXT_INPUT_CONTRACT && ($context->payload['include_priorities'] ?? false) === false) {
            $analysis['schema_version'] = self::CASTING_OUTPUT_CONTRACT;
            unset($analysis['casting_priorities'], $analysis['frame_priorities']);
        } elseif (in_array($analysis['schema_version'] ?? null, [self::POINT_REASONS_OUTPUT_CONTRACT, self::POINT_TACTICS_OUTPUT_CONTRACT], true)) {
            $analysis = $this->pointFormat($analysis, $context);
        }
        if (($context->payload['casting_sha256'] ?? null) === null && ($analysis['schema_version'] ?? null) === self::CASTING_OUTPUT_CONTRACT) {
            $analysis['schema_version'] = self::OUTPUT_CONTRACT;
            unset($analysis['selected_casting_candidate']);
        }

        return [...$result, 'analysis' => $analysis];
    }

    /** @param array<string, mixed> $analysis
     * @return array<string, mixed>
     */
    private function pointFormat(array $analysis, OperationContext $context): array
    {
        $includeReasons = ($context->payload['include_point_reasons'] ?? false) === true;
        $includeTactics = ($context->payload['include_point_tactics'] ?? false) === true;
        if ($includeReasons && $includeTactics) {
            return $analysis;
        }
        $analysis['schema_version'] = $includeReasons ? self::POINT_REASONS_OUTPUT_CONTRACT : self::CONTEXT_OUTPUT_CONTRACT;
        $omitted = ['tactics' => true, 'point' => true];
        if (! $includeReasons) {
            $omitted['reason'] = true;
        }
        foreach (['casting_priorities', 'frame_priorities'] as $key) {
            /** @var list<array<string,mixed>> $priorities */
            $priorities = $analysis[$key];
            $analysis[$key] = array_map(
                static fn(array $priority): array => array_diff_key($priority, $omitted),
                $priorities,
            );
        }
        /** @var list<array{kind:string,cells:list<string>}> $findings */
        $findings = $analysis['findings'];
        $observedCells = [];
        foreach ($findings as $finding) {
            if ($finding['kind'] === 'observation') {
                $observedCells = [...$observedCells, ...$finding['cells']];
            }
        }
        /** @var list<array{cell:string,priority:string}> $framePriorities */
        $framePriorities = $analysis['frame_priorities'];
        $analysis['frame_priorities'] = array_values(array_filter(
            $framePriorities,
            static fn(array $priority): bool => in_array($priority['cell'], $observedCells, true),
        ));
        return $analysis;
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
        $entry = is_array($photos) ? ($photos[0] ?? null) : null;
        $photo = is_array($entry) ? $entry : [];
        if (! is_string($input) || ! is_array($decoded)
            || ! is_array($facts) || ! is_array($photos)
            || ($photos === [] && ! is_string($context->payload['session_id'] ?? null))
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
        $session = $context->payload['session_id'] ?? null;
        if ($media === null && is_string($session)) {
            return;
        }
        if (! is_string($media) || ! is_string($sha)
            || (is_string($session) && !$this->sessions->hasPlacePhoto($context->userId, $session, $media))) {
            throw new AiUnavailable();
        }
        $projection = $this->photos->project($context->userId, $media, $sha);
        if ($projection->sha256 !== ($context->payload['projection_sha256'] ?? null)
            || $projection->revision !== ($context->payload['projection_revision'] ?? null)) {
            throw new AiUnavailable();
        }
    }
}
