<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Application\Feedback;

use App\Shared\Contracts\Ai\CheckedAiAnswer;
use App\Shared\Contracts\Recommendation\RecommendationFeedbackTargets;
use Illuminate\Contracts\Encryption\Encrypter;
use Illuminate\Database\ConnectionInterface;
use Ramsey\Uuid\Uuid;

/** Only server-validated, delivered advice can become a feedback target. */
final readonly class FeedbackTargets implements RecommendationFeedbackTargets
{
    public function __construct(private ConnectionInterface $db, private Encrypter $encryption) {}

    public function register(string $owner, CheckedAiAnswer $answer, string $taskVersion): array
    {
        /** @var array{task_type:string,recommendations:list<array<string,mixed>>} $decoded */
        $decoded = json_decode($answer->json(), true, flags: JSON_THROW_ON_ERROR);
        $ids = [];
        foreach ($decoded['recommendations'] as $advice) {
            $json = json_encode($advice, JSON_THROW_ON_ERROR);
            // Revalidation may shorten valid_until; it must not detach an existing vote.
            $id = Uuid::uuid5(Uuid::NAMESPACE_URL, json_encode([$owner, $answer->inputSha256, $decoded['task_type'], $taskVersion, $json], JSON_THROW_ON_ERROR))->toString();
            $this->db->table('recommendation_feedback')->insertOrIgnore([
                'id' => $id, 'user_id' => $owner, 'task_type' => $decoded['task_type'],
                'task_version' => $taskVersion, 'advice_ciphertext' => $this->encryption->encryptString($json),
                'created_at' => now(), 'updated_at' => now(),
            ]);
            $ids[] = $id;
        }
        return $ids;
    }
}
