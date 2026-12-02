<?php

declare(strict_types=1);

namespace App\Modules\Admin\Http\Controllers;

use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\AiAdmin\AiAdministration;
use App\Shared\Contracts\AiAdmin\AiAdminRecord;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use DateTimeImmutable;
use DateTimeZone;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** Super Admin only; registry changes do not activate transports or evaluate models. */
final readonly class AiController
{
    public function __construct(private AiAdministration $ai) {}

    public function metadata(Request $request): JsonResponse
    {
        self::keys($request, []);
        return new JsonResponse([/** @var array{task_types:list<string>,providers:list<array{id:string,available:bool}>,contracts:list<array{task_type:string,input_versions:list<string>,output_versions:list<string>}>,runtime:array{generation_activation_editable:bool,evaluations_available:bool,provider_activation_editable:bool}} */ 'data' => $this->ai->metadata()->data]);
    }

    public function models(Request $request): JsonResponse
    {
        self::keys($request, []);
        return new JsonResponse([/** @var list<array{key:string,provider:string,remote_model:string,accepts_images:bool,max_output_tokens:int,created_at:string}> */ 'data' => $this->list('models')]);
    }

    public function instructions(Request $request): JsonResponse
    {
        self::keys($request, []);
        return new JsonResponse([/** @var list<array{task_type:string,version:string,sha256:string,created_at:string}> */ 'data' => $this->list('instructions')]);
    }

    public function tasks(Request $request): JsonResponse
    {
        self::keys($request, []);
        return new JsonResponse([/** @var list<array{task_type:string,version:string,model_key:string,instruction_version:string,input_contract_version:string,output_contract_version:string,max_output_tokens:int,created_at:string}> */ 'data' => $this->list('task-configurations')]);
    }

    public function instruction(Request $request): JsonResponse
    {
        self::keys($request, ['task_type', 'version']);
        /** @var array<string,mixed> $valid */
        $valid = $request->validate(['task_type' => ['required', 'string', \Illuminate\Validation\Rule::enum(AiTaskType::class)], 'version' => ['required', 'string']]);
        return new JsonResponse([/** @var array{task_type:string,version:string,sha256:string,created_at:string,body:string} */ 'data' => $this->ai->instruction(AiTaskType::from(self::text($valid['task_type'])), self::text($valid['version']))->data]);
    }

    public function storeModel(Request $request): JsonResponse
    {
        $request->validate(['key' => ['required', 'string', 'max:128'], 'provider' => ['required', 'string', 'max:128'], 'remote_model' => ['required', 'string', 'max:128'], 'accepts_images' => ['required', 'boolean'], 'max_output_tokens' => ['required', 'integer', 'min:1', 'max:2147483647']]);
        $registration = $this->store($request, 'models', ['key', 'provider', 'remote_model', 'accepts_images', 'max_output_tokens']);
        /** @var array{key:string,provider:string,remote_model:string,accepts_images:bool,max_output_tokens:int,created_at:string} $data */
        $data = $registration->record->data;
        if ($registration->created) {
            return new JsonResponse(['data' => $data], 201);
        }
        return new JsonResponse(['data' => $data]);
    }

    public function storeInstruction(Request $request): JsonResponse
    {
        $request->validate(['task_type' => ['required', \Illuminate\Validation\Rule::enum(AiTaskType::class)], 'version' => ['required', 'string', 'max:128'], 'body' => ['required', 'string']]);
        $registration = $this->store($request, 'instructions', ['task_type', 'version', 'body']);
        /** @var array{task_type:string,version:string,sha256:string,created_at:string,body:string} $data */
        $data = $registration->record->data;
        if ($registration->created) {
            return new JsonResponse(['data' => $data], 201);
        }
        return new JsonResponse(['data' => $data]);
    }

    public function storeTask(Request $request): JsonResponse
    {
        $request->validate(['task_type' => ['required', \Illuminate\Validation\Rule::enum(AiTaskType::class)], 'version' => ['required', 'string'], 'model_key' => ['required', 'string'], 'instruction_version' => ['required', 'string'], 'input_contract_version' => ['required', 'string'], 'output_contract_version' => ['required', 'string'], 'max_output_tokens' => ['required', 'integer', 'min:1', 'max:2147483647']]);
        $registration = $this->store($request, 'task-configurations', ['task_type', 'version', 'model_key', 'instruction_version', 'input_contract_version', 'output_contract_version', 'max_output_tokens']);
        /** @var array{task_type:string,version:string,model_key:string,instruction_version:string,input_contract_version:string,output_contract_version:string,max_output_tokens:int,created_at:string} $data */
        $data = $registration->record->data;
        if ($registration->created) {
            return new JsonResponse(['data' => $data], 201);
        }
        return new JsonResponse(['data' => $data]);
    }

    public function budget(Request $request): JsonResponse
    {
        self::keys($request, []);
        return new JsonResponse([/** @var array{version:int,source:string,settings:array{enabled:bool,currency:string|null,daily:string|null,monthly:string|null,disabled_tasks:list<string>,estimates:array<string,array{version:string,ceiling:string}>},status:array{control:array{stopped:bool,reason:string|null,currency:string|null,changed_at:string,version:int},configured:bool,warnings:list<string>,currency?:string,daily?:array{exposure:string,limit:string,exhausted:bool},monthly?:array{exposure:string,limit:string,exhausted:bool},unresolved?:string}} */ 'data' => $this->ai->budget()->data]);
    }

    public function configureBudget(Request $request): JsonResponse
    {
        self::keys($request, ['base_version', 'settings', 'reason']);
        /** @var array<string,mixed> $valid */
        $valid = $request->validate(['base_version' => ['required', 'integer', 'min:0'], 'settings' => ['required', 'array:enabled,currency,daily,monthly,disabled_tasks,estimates'], 'settings.enabled' => ['required', 'boolean'], 'settings.currency' => ['present', 'nullable', 'string'], 'settings.daily' => ['present', 'nullable', 'string'], 'settings.monthly' => ['present', 'nullable', 'string'], 'settings.disabled_tasks' => ['present', 'array'], 'settings.estimates' => ['present', 'array'], 'reason' => ['required', 'string', 'min:3', 'max:500']]);
        /** @var array<string,mixed> $settings */
        $settings = is_array($valid['settings']) ? $valid['settings'] : [];
        return new JsonResponse([/** @var array{version:int,source:string,settings:array{enabled:bool,currency:string|null,daily:string|null,monthly:string|null,disabled_tasks:list<string>,estimates:array<string,array{version:string,ceiling:string}>},status:array{control:array{stopped:bool,reason:string|null,currency:string|null,changed_at:string,version:int},configured:bool,warnings:list<string>,currency?:string,daily?:array{exposure:string,limit:string,exhausted:bool},monthly?:array{exposure:string,limit:string,exhausted:bool},unresolved?:string}} */ 'data' => $this->ai->configureBudget(self::integer($valid['base_version']), $settings, self::text($valid['reason']))->data]);
    }

    public function controlBudget(Request $request): JsonResponse
    {
        self::keys($request, ['stopped', 'base_control_version', 'reason']);
        /** @var array<string,mixed> $valid */
        $valid = $request->validate(['stopped' => ['required', 'boolean'], 'base_control_version' => ['required', 'integer', 'min:0'], 'reason' => ['required', 'string', 'min:3', 'max:500']]);
        return new JsonResponse([/** @var array{version:int,source:string,settings:array{enabled:bool,currency:string|null,daily:string|null,monthly:string|null,disabled_tasks:list<string>,estimates:array<string,array{version:string,ceiling:string}>},status:array{control:array{stopped:bool,reason:string|null,currency:string|null,changed_at:string,version:int},configured:bool,warnings:list<string>,currency?:string,daily?:array{exposure:string,limit:string,exhausted:bool},monthly?:array{exposure:string,limit:string,exhausted:bool},unresolved?:string}} */ 'data' => $this->ai->controlBudget($request->boolean('stopped'), self::integer($valid['base_control_version']), self::text($valid['reason']))->data]);
    }

    public function usage(Request $request): JsonResponse
    {
        self::keys($request, ['from', 'until']);
        /** @var array<string,mixed> $valid */
        $valid = $request->validate(['from' => ['required', 'date_format:Y-m-d'], 'until' => ['required', 'date_format:Y-m-d', 'after:from']]);
        return new JsonResponse([/** @var array{from:string,until:string,requests:list<array{task_type:string,state:string,requests:string}>,calls:list<array{provider:string,state:string,calls:string,unknown_cost_calls:string,unknown_usage_calls:string}>,costs:list<array{provider:string,currency:string,reported_amount:string,reported_calls:string}>,usage:list<array{provider:string,meter:string,unit:string,quantity:string,calls:string}>,calls_by_task_provider:list<array{task_type:string,provider:string,state:string,calls:string,unknown_cost_calls:string,unknown_usage_calls:string}>,costs_by_task_provider:list<array{task_type:string,provider:string,currency:string,reported_amount:string,reported_calls:string}>,usage_by_task_provider:list<array{task_type:string,provider:string,meter:string,unit:string,quantity:string,calls:string}>} */ 'data' => $this->ai->usage(new DateTimeImmutable(self::text($valid['from']), new DateTimeZone('UTC')), new DateTimeImmutable(self::text($valid['until']), new DateTimeZone('UTC')))->data]);
    }

    /** @param list<string> $fields */
    private function store(Request $request, string $kind, array $fields): \App\Shared\Contracts\AiAdmin\AiAdminRegistration
    {
        self::keys($request, [...$fields, 'reason']);
        /** @var array<string,mixed> $valid */
        $valid = $request->validate(['reason' => ['required', 'string', 'min:3', 'max:500']]);
        /** @var array<string,mixed> $input */
        $input = $request->except('reason');
        $registration = $this->ai->register($kind, $input, self::text($valid['reason']));
        return $registration;
    }

    /** @return list<array<string,mixed>> */
    private function list(string $kind): array
    {
        return array_map(static fn(AiAdminRecord $record): array => $record->data, $this->ai->records($kind));
    }

    /** @param list<string> $allowed */
    private static function keys(Request $request, array $allowed): void
    {
        if (array_diff(array_keys($request->all()), $allowed) !== []) {
            throw ApiException::of(ErrorCode::ValidationFailed, extensions: ['errors' => ['configuration' => ['Unexpected configuration fields.']]]);
        }
    }

    private static function text(mixed $value): string
    {
        return is_string($value) ? $value : throw ApiException::of(ErrorCode::ValidationFailed);
    }

    private static function integer(mixed $value): int
    {
        return is_numeric($value) ? (int) $value : throw ApiException::of(ErrorCode::ValidationFailed);
    }
}
