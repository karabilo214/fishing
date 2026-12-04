<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application\NoBite;

use App\Modules\FishingSessions\Application\FishingHistory;
use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiGeneration;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\FishingHistory\ActiveFishingAdvice;
use App\Shared\Contracts\Operations\ConfidentialOperation;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\QuotaResultAccounting;
use App\Shared\Contracts\Quota\QuotaCharge;
use App\Shared\Contracts\Recommendation\RecommendationFeedbackTargets;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Carbon\CarbonImmutable;
use DateTimeImmutable;
use Illuminate\Contracts\Config\Repository;
use Illuminate\Contracts\Encryption\Encrypter;
use Illuminate\Database\ConnectionInterface;
use stdClass;
use Throwable;

final readonly class NoBiteHandler implements QuotaResultAccounting, ConfidentialOperation
{
    public const string TYPE = 'ai.no_bite_analysis';

    public function __construct(
        private AiGeneration $generation,
        private AiAnswerValidation $validation,
        private AiTaskRegistry $registry,
        private ConnectionInterface $db,
        private Encrypter $encryption,
        private Repository $config,
        private FishingHistory $sessions,
        private RecommendationFeedbackTargets $feedback,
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
        if ($this->config->get('no_bite.enabled') !== true) {
            throw new AiUnavailable();
        }
        $input = $this->input($context);
        $this->requireUnexpiredSnapshot($input);
        $generated = $this->generation->generate(AiTaskType::NoBiteAnalysis, $context, $input);
        return ['task_version' => $generated->taskVersion, 'answer' => $generated->answer->json()];
    }

    public function validateResult(OperationContext $context, array $result): array
    {
        if (!is_string($result['task_version'] ?? null) || !is_string($result['answer'] ?? null)) {
            throw new AiUnavailable();
        }
        $configuration = $this->registry->resolve(AiTaskType::NoBiteAnalysis, $result['task_version']);
        if ($configuration->inputContractVersion !== ActiveFishingAdvice::INPUT || $configuration->outputContractVersion !== 'ai-output/v2') {
            throw new AiUnavailable();
        }
        $checked = $this->validation->validate($configuration, $context, $this->input($context), $result['answer']);
        return ['session_id' => $context->payload['session_id'], 'source_revision' => $context->payload['source_revision'],
            'context_digest' => $context->payload['context_digest'], 'language' => $context->payload['language'],
            'recommendation' => json_decode($checked->json(), true, flags: JSON_THROW_ON_ERROR), 'task_version' => $result['task_version'],
            'checked_at' => $checked->checkedAt, 'warnings' => $checked->warnings, 'regulations' => $checked->regulations->value,
            'cache_valid_until' => null, 'quota_units' => 1,
            'feedback_ids' => $this->feedback->register($context->userId, $checked, $result['task_version'])];
    }

    public function consumesQuota(OperationContext $context, array $result): bool
    {
        return ($result['quota_units'] ?? null) === 1;
    }

    public function deliver(OperationContext $context, array $result): array
    {
        // A completed result is a dated historical analysis. Reading it never requests another analysis.
        $id = $context->payload['session_id'] ?? null;
        if (!is_string($id)) {
            throw new AiUnavailable();
        }
        $session = $this->sessions->get($context->userId, 'fishing_session', $id);
        if (($session['deleted'] ?? false) || ($result['session_id'] ?? null) !== $id
            || ($result['source_revision'] ?? null) !== ($context->payload['source_revision'] ?? null)
            || ($result['context_digest'] ?? null) !== ($context->payload['context_digest'] ?? null)
            || ($result['language'] ?? null) !== ($context->payload['language'] ?? null)) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        return $result;
    }

    private function requireUnexpiredSnapshot(string $input): void
    {
        $decoded = json_decode($input, flags: JSON_THROW_ON_ERROR);
        if (!$decoded instanceof stdClass || !($decoded->facts ?? null) instanceof stdClass
            || !($decoded->facts->sections ?? null) instanceof stdClass || !is_string($decoded->facts->collected_at ?? null)) {
            throw new AiUnavailable();
        }
        $collected = new DateTimeImmutable($decoded->facts->collected_at);
        $now = CarbonImmutable::now('UTC');
        foreach (get_object_vars($decoded->facts->sections) as $section) {
            if (!$section instanceof stdClass || !is_array($section->sources ?? null)) {
                throw new AiUnavailable();
            }
            foreach ([$section, ...$section->sources] as $source) {
                if ($source instanceof stdClass && is_string($source->expires_at ?? null)) {
                    $expiry = new DateTimeImmutable($source->expires_at);
                    if ($expiry > $collected && $expiry <= $now) {
                        throw new AiUnavailable();
                    }
                }
            }
        }
    }

    private function input(OperationContext $context): string
    {
        $cipher = $this->db->table('no_bite_inputs')->where('user_id', $context->userId)->where('operation_id', $context->operationId)->value('input_ciphertext');
        try {
            $plain = is_string($cipher) ? $this->encryption->decrypt($cipher, false) : null;
            if (!is_string($plain)) {
                throw new AiUnavailable();
            }
            $decoded = json_decode($plain, flags: JSON_THROW_ON_ERROR);
            if (!$decoded instanceof stdClass || ($decoded->schema_version ?? null) !== ActiveFishingAdvice::INPUT
                || ($decoded->task_type ?? null) !== AiTaskType::NoBiteAnalysis->value
                || ($decoded->language ?? null) !== ($context->payload['language'] ?? null)
                || ($decoded->request_context_digest ?? null) !== ($context->payload['context_digest'] ?? null)) {
                throw new AiUnavailable();
            }
            return $plain;
        } catch (Throwable) {
            throw new AiUnavailable();
        }
    }
}
