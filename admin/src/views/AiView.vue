<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'

import {
  aiApi,
  type AiBudget,
  type AiBudgetSettings,
  type AiInstruction,
  type AiInstructionDetail,
  type AiInstructionInput,
  type AiMetadata,
  type AiModel,
  type AiModelInput,
  type AiTaskConfiguration,
  type AiTaskInput,
  type AiUsage,
} from '@/api/ai'
import { ApiError } from '@/api/http'
import AiBudgetPanel from '@/components/ai/AiBudgetPanel.vue'
import AiInstructionForm from '@/components/ai/AiInstructionForm.vue'
import AiModelForm from '@/components/ai/AiModelForm.vue'
import AiRegistrationNotice from '@/components/ai/AiRegistrationNotice.vue'
import AiSectionNav, { type AiSection } from '@/components/ai/AiSectionNav.vue'
import AiTaskForm from '@/components/ai/AiTaskForm.vue'
import AiUsagePanel from '@/components/ai/AiUsagePanel.vue'
import ErrorBanner from '@/components/ErrorBanner.vue'
import { formatAiUtc } from '@/composables/aiFormat'
import { useErrorMessage } from '@/composables/useErrorMessage'
import { useAuthStore } from '@/stores/auth'

const auth = useAuthStore()
const { t, locale } = useI18n()
const errorMessage = useErrorMessage()
const allowed = computed(() => auth.admin?.roles.includes('super_admin') ?? false)
const section = ref<AiSection>('models')
const metadata = ref<AiMetadata | null>(null)
const models = ref<AiModel[]>([])
const instructions = ref<AiInstruction[]>([])
const tasks = ref<AiTaskConfiguration[]>([])
const budget = ref<AiBudget | null>(null)
const usage = ref<AiUsage | null>(null)
const instruction = ref<AiInstructionDetail | null>(null)
const busy = ref(false)
const usageBusy = ref(false)
const error = ref<string | null>(null)
const fields = ref<Record<string, string[]>>({})
const success = ref<string | null>(null)
const formRevision = ref({ models: 0, instructions: 0, tasks: 0 })
let generation = 0
let detailRequest = 0
let usageRequest = 0
let disposed = false
function valid(session: typeof auth.admin, version: number): boolean {
  return !disposed && allowed.value && auth.admin === session && generation === version
}
function clear(): void {
  busy.value = false
  usageBusy.value = false
  generation++
  detailRequest++
  usageRequest++
  metadata.value = null
  models.value = []
  instructions.value = []
  tasks.value = []
  budget.value = null
  usage.value = null
  instruction.value = null
  error.value = null
  fields.value = {}
  success.value = null
}
watch(
  () => auth.admin,
  () => {
    clear()
    if (allowed.value) void load()
  },
)
watch(section, () => {
  fields.value = {}
  error.value = null
  success.value = null
})
onUnmounted(() => {
  disposed = true
  clear()
})
function failure(e: unknown): void {
  error.value = e instanceof ApiError && e.status === 409 ? t('ai.conflict') : errorMessage(e)
  fields.value = e instanceof ApiError ? e.errors : {}
}
async function load(): Promise<void> {
  if (!allowed.value || busy.value) return
  const session = auth.admin,
    version = generation
  busy.value = true
  error.value = null
  try {
    const [meta, modelRows, instructionRows, taskRows, budgetState] = await Promise.all([
      aiApi.metadata(),
      aiApi.models(),
      aiApi.instructions(),
      aiApi.tasks(),
      aiApi.budget(),
    ])
    if (!valid(session, version)) return
    metadata.value = meta
    models.value = modelRows
    instructions.value = instructionRows
    tasks.value = taskRows
    budget.value = budgetState
  } catch (e) {
    if (valid(session, version)) failure(e)
  } finally {
    if (valid(session, version)) busy.value = false
  }
}
async function mutate(action: () => Promise<void>): Promise<void> {
  if (!allowed.value || busy.value) return
  const session = auth.admin,
    version = generation
  busy.value = true
  error.value = null
  success.value = null
  fields.value = {}
  try {
    await action()
    if (valid(session, version)) success.value = t('ai.saved')
  } catch (e) {
    if (valid(session, version)) failure(e)
  } finally {
    if (valid(session, version)) busy.value = false
  }
}
async function registerModel(input: AiModelInput): Promise<void> {
  const session = auth.admin,
    version = generation
  await mutate(async () => {
    const row = await aiApi.registerModel(input)
    if (valid(session, version)) {
      models.value = [...models.value.filter((item) => item.key !== row.key), row]
      formRevision.value.models++
    }
  })
}
async function registerInstruction(input: AiInstructionInput): Promise<void> {
  const session = auth.admin,
    version = generation
  await mutate(async () => {
    const row = await aiApi.registerInstruction(input)
    if (valid(session, version)) {
      instructions.value = [
        ...instructions.value.filter(
          (item) => item.task_type !== row.task_type || item.version !== row.version,
        ),
        row,
      ]
      instruction.value = row
      formRevision.value.instructions++
    }
  })
}
async function registerTask(input: AiTaskInput): Promise<void> {
  const session = auth.admin,
    version = generation
  await mutate(async () => {
    const row = await aiApi.registerTask(input)
    if (valid(session, version)) {
      tasks.value = [
        ...tasks.value.filter(
          (item) => item.task_type !== row.task_type || item.version !== row.version,
        ),
        row,
      ]
      formRevision.value.tasks++
    }
  })
}
async function showInstruction(row: AiInstruction): Promise<void> {
  if (!allowed.value) return
  const request = ++detailRequest,
    session = auth.admin,
    version = generation
  instruction.value = null
  error.value = null
  try {
    const result = await aiApi.instruction(row.task_type, row.version)
    if (request === detailRequest && valid(session, version)) instruction.value = result
  } catch (e) {
    if (request === detailRequest && valid(session, version)) failure(e)
  }
}
async function saveBudget(
  baseVersion: number,
  settings: AiBudgetSettings,
  reason: string,
): Promise<void> {
  const session = auth.admin,
    version = generation
  await mutate(async () => {
    const row = await aiApi.updateBudget(baseVersion, settings, reason)
    if (valid(session, version)) budget.value = row
  })
}
async function controlBudget(
  baseControlVersion: number,
  stopped: boolean,
  reason: string,
): Promise<void> {
  const session = auth.admin,
    version = generation
  await mutate(async () => {
    const row = await aiApi.controlBudget(baseControlVersion, stopped, reason)
    if (valid(session, version)) budget.value = row
  })
}
async function loadUsage(from: string, until: string): Promise<void> {
  if (!allowed.value || usageBusy.value) return
  if (!from || !until || from >= until) {
    error.value = t('ai.invalidPeriod')
    return
  }
  const request = ++usageRequest,
    session = auth.admin,
    version = generation
  usageBusy.value = true
  error.value = null
  try {
    const row = await aiApi.usage(from, until)
    if (request === usageRequest && valid(session, version)) usage.value = row
  } catch (e) {
    if (request === usageRequest && valid(session, version)) failure(e)
  } finally {
    if (request === usageRequest && valid(session, version)) usageBusy.value = false
  }
}
onMounted(load)
</script>

<template>
  <template v-if="allowed">
    <h1 class="mb-3 text-2xl font-bold">{{ t('ai.title') }}</h1>
    <AiRegistrationNotice />
    <button type="button" class="mb-4 min-h-11 text-brand underline" :disabled="busy" @click="load">
      {{ t('ai.reload') }}
    </button>
    <ErrorBanner :message="error" class="mb-4" />
    <p v-if="success" role="status" class="mb-4 text-success">{{ success }}</p>
    <p v-if="busy" role="status">{{ t('ai.loading') }}</p>
    <AiSectionNav v-model="section" />
    <template v-if="metadata">
      <section v-show="section === 'models'" class="space-y-4">
        <h2 class="text-xl font-semibold">{{ t('ai.sections.models') }}</h2>
        <p>{{ t('ai.immutable') }}</p>
        <div v-for="provider in metadata.providers" :key="provider.id" class="text-sm">
          <code>{{ provider.id }}</code> ·
          {{ t(provider.available ? 'ai.adapterAvailable' : 'ai.adapterUnavailable') }}
        </div>
        <div class="overflow-x-auto">
          <table class="w-full bg-white text-left text-sm">
            <thead>
              <tr>
                <th class="p-3">{{ t('ai.modelKey') }}</th>
                <th class="p-3">{{ t('ai.provider') }}</th>
                <th class="p-3">{{ t('ai.remoteModel') }}</th>
                <th class="p-3">{{ t('ai.images') }}</th>
                <th class="p-3">{{ t('ai.maxOutput') }}</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="row in models" :key="row.key" class="border-t border-line">
                <td class="p-3">{{ row.key }}</td>
                <td class="p-3">{{ row.provider }}</td>
                <td class="p-3">{{ row.remote_model }}</td>
                <td class="p-3">{{ t(row.accepts_images ? 'ai.yes' : 'ai.no') }}</td>
                <td class="p-3">{{ row.max_output_tokens }}</td>
              </tr>
            </tbody>
          </table>
        </div>
        <p v-if="!models.length">{{ t('ai.empty') }}</p>
        <AiModelForm
          :key="formRevision.models"
          :providers="metadata.providers.map((item) => item.id)"
          :busy="busy"
          :errors="fields"
          @submit="registerModel"
        />
      </section>
      <section v-show="section === 'instructions'" class="space-y-4">
        <h2 class="text-xl font-semibold">{{ t('ai.sections.instructions') }}</h2>
        <p>{{ t('ai.immutable') }}</p>
        <div class="overflow-x-auto">
          <table class="w-full bg-white text-left text-sm">
            <thead>
              <tr>
                <th class="p-3">{{ t('ai.taskType') }}</th>
                <th class="p-3">{{ t('ai.version') }}</th>
                <th class="p-3">{{ t('ai.hash') }}</th>
                <th class="p-3">{{ t('ai.created') }}</th>
                <th />
              </tr>
            </thead>
            <tbody>
              <tr
                v-for="row in instructions"
                :key="`${row.task_type}/${row.version}`"
                class="border-t border-line"
              >
                <td class="p-3">{{ row.task_type }}</td>
                <td class="p-3">{{ row.version }}</td>
                <td class="break-all p-3 font-mono">{{ row.sha256 }}</td>
                <td class="p-3">{{ formatAiUtc(row.created_at, locale) }}</td>
                <td class="p-3">
                  <button
                    type="button"
                    class="min-h-11 text-brand underline"
                    @click="showInstruction(row)"
                  >
                    {{ t('ai.showInstruction') }}
                  </button>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <p v-if="!instructions.length">{{ t('ai.empty') }}</p>
        <section v-if="instruction" class="rounded-xl border border-line bg-white p-4">
          <h3 class="font-semibold">{{ instruction.task_type }} · {{ instruction.version }}</h3>
          <p class="break-all font-mono">{{ instruction.sha256 }}</p>
          <pre class="mt-3 whitespace-pre-wrap break-words" v-text="instruction.body" />
        </section>
        <AiInstructionForm
          :key="formRevision.instructions"
          :task-types="metadata.task_types"
          :busy="busy"
          :errors="fields"
          @submit="registerInstruction"
        />
      </section>
      <section v-show="section === 'tasks'" class="space-y-4">
        <h2 class="text-xl font-semibold">{{ t('ai.sections.tasks') }}</h2>
        <p>{{ t('ai.immutable') }}</p>
        <div
          v-for="row in tasks"
          :key="`${row.task_type}/${row.version}`"
          class="rounded-xl border border-line bg-white p-4"
        >
          <h3 class="font-semibold">{{ row.task_type }} · {{ row.version }}</h3>
          <dl>
            <dt>{{ t('ai.modelKey') }}</dt>
            <dd>{{ row.model_key }}</dd>
            <dt>{{ t('ai.instructionVersion') }}</dt>
            <dd>{{ row.instruction_version }}</dd>
            <dt>{{ t('ai.inputContract') }}</dt>
            <dd>{{ row.input_contract_version }}</dd>
            <dt>{{ t('ai.outputContract') }}</dt>
            <dd>{{ row.output_contract_version }}</dd>
            <dt>{{ t('ai.maxOutput') }}</dt>
            <dd>{{ row.max_output_tokens }}</dd>
          </dl>
        </div>
        <p v-if="!tasks.length">{{ t('ai.empty') }}</p>
        <AiTaskForm
          :key="formRevision.tasks"
          :task-types="metadata.task_types"
          :model-keys="models.map((item) => item.key)"
          :instructions="instructions"
          :contracts="metadata.contracts"
          :busy="busy"
          :errors="fields"
          @submit="registerTask"
        />
      </section>
      <section v-show="section === 'costs'">
        <AiBudgetPanel
          v-if="budget"
          :budget="budget"
          :task-types="metadata.task_types"
          :model-keys="models.map((item) => item.key)"
          :busy="busy"
          :errors="fields"
          @save="saveBudget"
          @control="controlBudget"
        />
        <AiUsagePanel :usage="usage" :busy="usageBusy" @load="loadUsage" />
      </section>
    </template>
  </template>
  <ErrorBanner v-else :message="t('errors.forbidden')" />
</template>
