<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Application\Recognition;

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
use Illuminate\Contracts\Encryption\Encrypter;
use Illuminate\Database\ConnectionInterface;

final readonly class RecognitionHandler implements QuotaResultAccounting, ConfidentialOperation
{
    public const string TYPE = 'ai.tackle_recognition';
    public function __construct(private AiGeneration $generation, private AiTaskRegistry $registry, private AiAnswerValidation $validation, private PrivateAiPhotos $photos, private Repository $config, private ConnectionInterface $db, private Encrypter $encryption) {}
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
        if ($this->config->get('tackle.recognition_enabled') !== true) {
            throw new AiUnavailable();
        }
        $this->requireSource($context);
        $input = $this->input($context);
        $generated = $this->generation->generate(AiTaskType::TackleRecognition, $context, $input);
        $this->db->table('tackle_recognition_inputs')->where('operation_id', $context->operationId)->where('user_id', $context->userId)->update(['generated' => true]);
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
        $checked = $this->validation->validate($this->registry->resolve(AiTaskType::TackleRecognition, $version), $context, $this->input($context), $answer);
        return ['recognition' => json_decode($checked->json(), true, flags: JSON_THROW_ON_ERROR), 'task_version' => $version, 'checked_at' => $checked->checkedAt, 'warnings' => $checked->warnings,
            'quota_units' => 1, 'media_id' => $context->payload['media_id'], 'source_sha256' => $context->payload['source_sha256']];
    }
    public function consumesQuota(OperationContext $context, array $result): bool
    {
        return ($result['quota_units'] ?? null) === 1;
    }
    public function deliver(OperationContext $context, array $result): array
    {
        if (! is_array($result['recognition'] ?? null)) {
            throw new AiUnavailable();
        }
        return $this->validateResult($context, ['task_version' => $result['task_version'] ?? null, 'answer' => json_encode($result['recognition'], JSON_THROW_ON_ERROR)]);
    }
    private function input(OperationContext $context): string
    {
        $cipher = $this->db->table('tackle_recognition_inputs')->where('operation_id', $context->operationId)->where('user_id', $context->userId)->value('input_ciphertext');
        if (! is_string($cipher)) {
            throw new AiUnavailable();
        }
        $input = $this->encryption->decrypt($cipher, false);
        return is_string($input) ? $input : throw new AiUnavailable();
    }
    private function requireSource(OperationContext $context): void
    {
        $media = $context->payload['media_id'] ?? null;
        $sha = $context->payload['source_sha256'] ?? null;
        if (! is_string($media) || ! is_string($sha)) {
            throw new AiUnavailable();
        }
        $projection = $this->photos->project($context->userId, $media, $sha);
        if ($projection->sha256 !== ($context->payload['projection_sha256'] ?? null) || $projection->revision !== ($context->payload['projection_revision'] ?? null)) {
            throw new AiUnavailable();
        }
    }
}
