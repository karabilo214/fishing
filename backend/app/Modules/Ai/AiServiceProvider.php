<?php

declare(strict_types=1);

namespace App\Modules\Ai;

use App\Modules\Ai\Application\Evaluation\EvaluationCorpus;
use App\Modules\Ai\Application\Generation\GenerationGateway;
use App\Modules\Ai\Application\Generation\ModelAdapters;
use App\Modules\Ai\Application\Generation\TaskPlan;
use App\Modules\Ai\Application\Instructions\BundledInstructions;
use App\Modules\Ai\Application\Instructions\RankingInstructions;
use App\Modules\Ai\Application\JsonContracts;
use App\Modules\Ai\Application\TaskRegistry;
use App\Modules\Ai\Application\Validation\AnswerValidator;
use App\Modules\Ai\Application\Validation\ObjectAccess;
use App\Modules\Ai\Application\Validation\UnknownRegulations;
use App\Modules\Ai\Infrastructure\Console\BudgetCommand;
use App\Modules\Ai\Infrastructure\Console\EvaluateCommand;
use App\Modules\Ai\Infrastructure\Console\ExportContractCommand;
use App\Modules\Ai\Infrastructure\Console\ExportEvaluationCommand;
use App\Modules\Ai\Infrastructure\Console\ExportInstructionsCommand;
use App\Modules\Ai\Infrastructure\Console\ImportInstructionsCommand;
use App\Modules\Ai\Infrastructure\Console\ImportRegistryCommand;
use App\Modules\Ai\Infrastructure\Console\ListRegistryCommand;
use App\Modules\Ai\Infrastructure\Console\ShowInstructionsCommand;
use App\Modules\Ai\Infrastructure\Console\UsageCommand;
use App\Modules\Ai\Infrastructure\Http\AnthropicMessagesAdapter;
use App\Modules\Ai\Infrastructure\Http\OpenAiResponsesAdapter;
use App\Modules\Ai\Infrastructure\JsonSchema\ContractSchemas;
use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiGeneration;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiModelAdapter;
use App\Shared\Contracts\Ai\AiObjectVerifier;
use App\Shared\Contracts\Ai\AiRegulationVerifier;
use App\Shared\Contracts\Ai\AiTaskPlan;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use Illuminate\Contracts\Foundation\Application;
use LogicException;

final class AiServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->bind(\App\Shared\Contracts\AiAdmin\AiAdministration::class, \App\Modules\Ai\Application\Admin\Administration::class);
        $this->app->singleton(\App\Modules\Ai\Application\Instructions\PlacePhotoInstructions::class, fn(): \App\Modules\Ai\Application\Instructions\PlacePhotoInstructions => new \App\Modules\Ai\Application\Instructions\PlacePhotoInstructions($this->modulePath('Resources/instructions/v2/place_photo_analysis.txt')));
        $this->app->singleton(\App\Modules\Ai\Application\Instructions\FishInstructions::class, fn(): \App\Modules\Ai\Application\Instructions\FishInstructions => new \App\Modules\Ai\Application\Instructions\FishInstructions($this->modulePath('Resources/instructions/v2/fish_recognition.txt')));
        $this->app->singleton(RankingInstructions::class, fn(): RankingInstructions => new RankingInstructions($this->modulePath('Resources/instructions/ranking/v1/instruction.txt')));
        $this->app->singleton(BundledInstructions::class, fn(): BundledInstructions => new BundledInstructions($this->modulePath('Resources/instructions/v1')));
        $this->app->singleton(EvaluationCorpus::class, fn(): EvaluationCorpus => new EvaluationCorpus($this->modulePath('Resources/evaluation/cases.v1.jsonl')));
        $this->app->singleton(ObjectAccess::class, static function (Application $app): ObjectAccess {
            $verifiers = [];
            foreach ($app->tagged(AiObjectVerifier::TAG) as $verifier) {
                if (! $verifier instanceof AiObjectVerifier) {
                    throw new LogicException('Invalid AI object verifier.');
                }
                $verifiers[] = $verifier;
            }
            return new ObjectAccess($verifiers);
        });
        $this->app->singleton(OpenAiResponsesAdapter::class);
        $this->app->singleton(AnthropicMessagesAdapter::class);
        $this->app->tag([OpenAiResponsesAdapter::class, AnthropicMessagesAdapter::class], AiModelAdapter::TAG);
        $this->app->singleton(ModelAdapters::class, static function (Application $app): ModelAdapters {
            $adapters = [];
            foreach ($app->tagged(AiModelAdapter::TAG) as $adapter) {
                if (! $adapter instanceof AiModelAdapter) {
                    throw new LogicException('Invalid AI model adapter.');
                }
                $adapters[] = $adapter;
            }
            return new ModelAdapters($adapters);
        });
        $this->app->singleton(AiGeneration::class, GenerationGateway::class);
        $this->app->singleton(AiTaskPlan::class, TaskPlan::class);
        $this->app->singleton(AiTaskRegistry::class, TaskRegistry::class);
        $this->app->singleton(AiRegulationVerifier::class, UnknownRegulations::class);
        $this->app->singleton(AiAnswerValidation::class, AnswerValidator::class);
        $this->app->singleton(ContractSchemas::class, fn(): ContractSchemas => new ContractSchemas($this->modulePath('Resources/schemas')));
        $this->app->singleton(AiJsonContracts::class, JsonContracts::class);
    }

    public function boot(): void
    {
        parent::boot();
        if ($this->app->runningInConsole()) {
            $this->commands([ShowInstructionsCommand::class, ExportInstructionsCommand::class, ImportInstructionsCommand::class, EvaluateCommand::class, ExportEvaluationCommand::class, BudgetCommand::class, ImportRegistryCommand::class, ListRegistryCommand::class, ExportContractCommand::class, UsageCommand::class]);
        }
    }
}
