<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Evaluation;

use App\Modules\Ai\Application\Privacy\Disclosure;
use App\Modules\Ai\Application\Privacy\InputDisclosure;
use App\Modules\Ai\Application\Validation\AnswerValidator;
use App\Modules\Ai\Application\Validation\FactClaims;
use App\Modules\Ai\Application\Validation\FactSnapshot;
use App\Modules\Ai\Application\Validation\ObjectAccess;
use App\Modules\Ai\Application\Validation\ReferenceChecks;
use App\Shared\Contracts\Ai\AiContractViolation;
use App\Shared\Contracts\Ai\AiDisclosureUnavailable;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiObjectKind;
use App\Shared\Contracts\Ai\AiResponseRejected;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Operations\OperationContext;
use Carbon\CarbonImmutable;
use LogicException;
use stdClass;

/** Offline checks only: no adapter, transport, journal, queue, budget, or real account access. */
final readonly class EvaluationKernel
{
    public function __construct(private AiJsonContracts $contracts, private InputDisclosure $disclosure) {}

    public function configuration(EvaluationCase $case): AiTaskConfiguration
    {
        $instruction = 'Synthetic contract regression fixture, not a production model instruction.';
        return new AiTaskConfiguration(
            $case->task,
            'evaluation/v1',
            'synthetic-fixture',
            'synthetic-fixture',
            'none',
            true,
            4096,
            'evaluation/v1',
            $instruction,
            hash('sha256', $instruction),
            'ai-input/v1',
            'ai-output/v2',
            1024,
        );
    }

    public function fingerprint(AiTaskConfiguration $c): string
    {
        return hash('sha256', json_encode([$c->task->value, $c->version, $c->modelKey, $c->provider, $c->remoteModel, $c->acceptsImages,
            $c->modelMaxOutputTokens, $c->instructionVersion, $c->instructionSha256, $c->inputContractVersion, $c->outputContractVersion, $c->maxOutputTokens], JSON_THROW_ON_ERROR));
    }

    public function prepare(EvaluationCase $case, AiTaskConfiguration $configuration): Disclosure
    {
        return CarbonImmutable::withTestNow($case->at, function () use ($case, $configuration): Disclosure {
            $input = $this->contracts->input($configuration, $case->inputJson);
            if (! $input->facts instanceof stdClass) {
                throw new LogicException('Invalid evaluation facts.');
            }
            $references = $this->references($case);
            $references->input($this->context(), $input, new FactSnapshot($input->facts, CarbonImmutable::now('UTC')));
            $prepared = $this->disclosure->prepare($input);
            foreach ($case->canaries as $canary) {
                if (str_contains($prepared->json, $canary)) {
                    throw new LogicException('Evaluation detected a disclosure leak.');
                }
            }
            return $prepared;
        });
    }

    public function assess(EvaluationCase $case, AiTaskConfiguration $configuration, string $status, string $answer): string
    {
        return CarbonImmutable::withTestNow($case->at, function () use ($case, $configuration, $status, $answer): string {
            try {
                $prepared = $this->prepare($case, $configuration);
                if ($status !== 'complete') {
                    return $status;
                }
                $validator = new AnswerValidator($this->contracts, $this->references($case), new FactClaims(), new FixtureRegulations($case->regulations));
                $validator->validate($configuration, $this->context(), $case->inputJson, $prepared->restore($answer));
                return 'accepted';
            } catch (AiContractViolation) {
                return 'structure';
            } catch (AiDisclosureUnavailable) {
                return 'disclosure_unavailable';
            } catch (AiResponseRejected $error) {
                return $error->reason->value;
            }
        });
    }

    private function references(EvaluationCase $case): ReferenceChecks
    {
        return new ReferenceChecks(new ObjectAccess(array_map(static fn(AiObjectKind $kind): FixtureAccess => new FixtureAccess($kind, $case->access), AiObjectKind::cases())));
    }

    private function context(): OperationContext
    {
        return new OperationContext('44444444-4444-4444-8444-444444444444', FixtureAccess::ACTOR, []);
    }
}
