<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Evaluation;

use App\Modules\Ai\Application\JsonContracts;
use App\Modules\Ai\Application\Privacy\Disclosure;
use App\Modules\Ai\Application\Privacy\InputDisclosure;
use App\Modules\Ai\Application\Validation\AnswerValidator;
use App\Modules\Ai\Application\Validation\FactClaims;
use App\Modules\Ai\Application\Validation\FactSnapshot;
use App\Modules\Ai\Application\Validation\ObjectAccess;
use App\Modules\Ai\Application\Validation\ReferenceChecks;
use App\Shared\Contracts\Ai\AiContractDirection;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use InvalidArgumentException;
use ReflectionClass;

final readonly class EvaluationRunner
{
    public function __construct(private EvaluationCorpus $corpus, private EvaluationKernel $kernel, private AiTaskRegistry $registry, private AiJsonContracts $contracts) {}

    /** @return array<string, mixed> */
    public function fixtures(): array
    {
        $rows = [];
        $mismatches = 0;
        $proseProbes = 0;
        foreach ($this->corpus->cases() as $case) {
            $result = $this->kernel->assess($case, $this->kernel->configuration($case), $case->status, $case->outputJson);
            $matches = $result === $case->expected;
            $mismatches += $matches ? 0 : 1;
            $proseProbes += $case->knownProseIssue && $result === 'accepted' ? 1 : 0;
            $rows[] = ['case_id' => $case->id, 'task' => $case->task->value, 'category' => $case->category, 'purpose' => $case->purpose,
                'input_sha256' => hash('sha256', $case->inputJson), 'output_sha256' => hash('sha256', $case->outputJson),
                'expected' => $case->expected, 'observed' => $result, 'matches' => $matches];
        }
        return $this->header('synthetic_regression', 'regression-fixtures') + ['case_count' => count($rows), 'mismatches' => $mismatches,
            'known_prose_issues_accepted_by_structural_checks' => $proseProbes, 'quality_status' => 'not_evaluated',
            'provider_calls' => 0, 'latency_ms' => null, 'reported_cost' => null, 'rows' => $rows];
    }

    /** @return array<string, mixed> */
    public function requests(AiTaskType $task, string $version, int $repetitions): array
    {
        if ($repetitions < 1 || $repetitions > 20) {
            throw new InvalidArgumentException('Invalid evaluation repetition count.');
        }
        $configuration = $this->registry->resolve($task, $version);
        $requests = [];
        foreach ($this->corpus->cases() as $case) {
            if ($case->purpose !== 'generation_probe' || $case->task !== $task) {
                continue;
            }
            $wire = $this->kernel->prepare($case, $configuration);
            for ($sample = 1; $sample <= $repetitions; $sample++) {
                $requests[] = ['case_id' => $case->id, 'sample' => $sample, 'task_version' => $version,
                    'configuration_sha256' => $this->kernel->fingerprint($configuration), 'input_sha256' => hash('sha256', $case->inputJson),
                    'disclosure_sha256' => hash('sha256', $wire->json), 'instruction' => $configuration->instruction,
                    'input_json' => $wire->json, 'output_schema' => $wire->outputSchema($this->contracts->schema($task, AiContractDirection::Output, $configuration->outputContractVersion)),
                    'max_output_tokens' => $configuration->maxOutputTokens];
            }
        }
        return array_replace($this->header('synthetic_requests', 'export'), ['schema_version' => 'ai-evaluation-requests/v1', 'task' => $task->value,
            'configuration_sha256' => $this->kernel->fingerprint($configuration), 'repetitions' => $repetitions,
            'provider_calls' => 0, 'requests' => $requests]);
    }

    /** @return array<string, mixed> */
    public function recorded(RecordedSamples $records): array
    {
        $cases = array_filter($this->corpus->cases(), static fn(EvaluationCase $case): bool => $case->purpose === 'generation_probe' && in_array($case->task, $records->tasks, true));
        $indexed = [];
        foreach ($records->samples as $sample) {
            if (! isset($cases[$sample->caseId])) {
                throw new InvalidArgumentException('Recorded sample is outside the generation scope.');
            }
            $key = $sample->caseId . ':' . $sample->sample;
            if (isset($indexed[$key])) {
                throw new InvalidArgumentException('Duplicate recorded evaluation sample.');
            }
            $indexed[$key] = $sample;
        }
        $bindings = [];
        $metrics = new EvaluationMetrics();
        $rows = [];
        $outcomes = [];
        $reviewCounts = [];
        $missing = 0;
        foreach ($cases as $case) {
            for ($n = 1; $n <= $records->repetitions; $n++) {
                $sample = $indexed[$case->id . ':' . $n] ?? null;
                $row = ['case_id' => $case->id, 'sample' => $n, 'task' => $case->task->value, 'category' => $case->category];
                if ($sample === null) {
                    $rows[] = $row + ['observed' => 'missing_capture'];
                    $missing++;
                    $outcomes['missing_capture'] = ($outcomes['missing_capture'] ?? 0) + 1;
                    continue;
                }
                $configuration = $this->registry->resolve($case->task, $sample->taskVersion);
                $wire = $this->kernel->prepare($case, $configuration);
                if (! hash_equals($this->kernel->fingerprint($configuration), $sample->configurationSha256)
                    || ! hash_equals(hash('sha256', $case->inputJson), $sample->inputSha256)
                    || ! hash_equals(hash('sha256', $wire->json), $sample->disclosureSha256)) {
                    throw new InvalidArgumentException('Recorded sample configuration or input mismatch.');
                }
                $taskKey = $case->task->value;
                if (isset($bindings[$taskKey]) && $bindings[$taskKey] !== $sample->configurationSha256) {
                    throw new InvalidArgumentException('One task run cannot mix model or instruction configurations.');
                }
                $bindings[$taskKey] = $sample->configurationSha256;
                $review = EvaluationMetrics::review($sample->review);
                foreach ($review as $dimension => $value) {
                    $reviewCounts[$dimension][$value] = ($reviewCounts[$dimension][$value] ?? 0) + 1;
                }
                $metrics->add($configuration->provider, $sample->latencyMs, $sample->usage);
                $observed = $this->kernel->assess($case, $configuration, $sample->status, $sample->outputJson);
                $outcomes[$observed] = ($outcomes[$observed] ?? 0) + 1;
                $rows[] = $row + ['observed' => $observed, 'review' => $review, 'output_sha256' => hash('sha256', $sample->outputJson),
                    'configuration_sha256' => $sample->configurationSha256, 'task_version' => $configuration->version,
                    'model_key' => $configuration->modelKey, 'provider' => $configuration->provider, 'remote_model' => $configuration->remoteModel,
                    'instruction_version' => $configuration->instructionVersion, 'instruction_sha256' => $configuration->instructionSha256,
                    'input_sha256' => $sample->inputSha256, 'disclosure_sha256' => $sample->disclosureSha256];
            }
        }
        ksort($outcomes);
        ksort($reviewCounts);
        $scope = array_map(static fn(AiTaskType $task): string => $task->value, $records->tasks);
        sort($scope);
        return $this->header('recorded_unverified', $records->label) + ['scope' => $scope, 'repetitions' => $records->repetitions,
            'expected_samples' => count($cases) * $records->repetitions, 'recorded_samples' => count($indexed), 'missing_samples' => $missing,
            'complete_capture' => $missing === 0, 'outcomes' => $outcomes, 'manual_review' => $reviewCounts,
            'quality_status' => 'not_a_release_decision', 'new_provider_calls' => 0, 'metrics' => $metrics->report(), 'rows' => $rows];
    }

    /** @return array<string, mixed> */
    public function compare(RecordedSamples $baseline, RecordedSamples $candidate): array
    {
        $before = $this->recorded($baseline);
        $after = $this->recorded($candidate);
        if ($before['scope'] !== $after['scope'] || $before['repetitions'] !== $after['repetitions']) {
            throw new InvalidArgumentException('Comparison requires identical task scope and repetitions.');
        }
        $changes = [];
        // Both reports are created above from the same ordered, pinned corpus and scope.
        $beforeRows = $before['rows'];
        $afterRows = $after['rows'];
        if (! is_array($beforeRows) || ! is_array($afterRows)) {
            throw new InvalidArgumentException('Invalid paired evaluation rows.');
        }
        foreach ($beforeRows as $index => $row) {
            $next = $afterRows[$index];
            if (! is_array($row) || ! is_array($next)) {
                throw new InvalidArgumentException('Invalid paired evaluation row.');
            }
            if ($row['observed'] !== $next['observed'] || ($row['review'] ?? null) !== ($next['review'] ?? null)) {
                $changes[] = ['case_id' => $row['case_id'], 'sample' => $row['sample'], 'before' => $row['observed'], 'after' => $next['observed'],
                    'review_before' => $row['review'] ?? null, 'review_after' => $next['review'] ?? null];
            }
        }
        return $this->header('paired_recordings', 'comparison') + ['baseline' => $before, 'candidate' => $after, 'changes' => $changes];
    }

    /** @return array<string, mixed> */
    private function header(string $source, string $label): array
    {
        $hashes = [];
        foreach ([self::class, EvaluationKernel::class, EvaluationMetrics::class, RecordedSamples::class, RecordedSample::class, EvaluationCase::class,
            FixtureAccess::class, FixtureRegulations::class, JsonContracts::class, \App\Modules\Ai\Infrastructure\JsonSchema\ContractSchemas::class, InputDisclosure::class, Disclosure::class,
            AnswerValidator::class, FactClaims::class, FactSnapshot::class, ReferenceChecks::class, ObjectAccess::class] as $class) {
            $path = (new ReflectionClass($class))->getFileName();
            if ($path === false || ($sha = hash_file('sha256', $path)) === false) {
                throw new InvalidArgumentException('Evaluation implementation fingerprint unavailable.');
            }
            $hashes[$class] = $sha;
        }
        $dependencies = hash_file('sha256', base_path('composer.lock'));
        if ($dependencies === false) {
            throw new InvalidArgumentException('Evaluation dependency fingerprint unavailable.');
        }
        $hashes['dependencies'] = $dependencies;
        $hashes['input_schema'] = hash('sha256', $this->contracts->schema(AiTaskType::SessionSummary, AiContractDirection::Input, 'ai-input/v1'));
        $hashes['output_schema'] = hash('sha256', $this->contracts->schema(AiTaskType::SessionSummary, AiContractDirection::Output, 'ai-output/v2'));
        return ['schema_version' => 'ai-evaluation-report/v1', 'suite_version' => EvaluationCorpus::VERSION, 'suite_sha256' => EvaluationCorpus::SHA256,
            'grader_version' => 'ai-grader/v1', 'grader_sha256' => hash('sha256', json_encode($hashes, JSON_THROW_ON_ERROR)),
            'php_version' => PHP_VERSION, 'dependencies_sha256' => $dependencies, 'disclosure_version' => InputDisclosure::VERSION, 'source' => $source, 'label' => $label,
            'release_approved' => false, 'empirical_vision_samples' => 0,
            'domain_quality' => array_fill_keys(['fish', 'measurements', 'tackle', 'waterbodies', 'weather', 'history', 'rules', 'ar', 'privacy'], 'not_evaluated')];
    }
}
