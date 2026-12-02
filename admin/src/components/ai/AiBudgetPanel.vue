<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'

import type { AiBudget, AiBudgetSettings } from '@/api/ai'
import { formatAiUtc } from '@/composables/aiFormat'
import FormField from '@/components/FormField.vue'
import PrimaryButton from '@/components/PrimaryButton.vue'

const props = defineProps<{
  budget: AiBudget
  taskTypes: string[]
  modelKeys: string[]
  busy?: boolean
  errors?: Record<string, string[]>
}>()
const emit = defineEmits<{
  save: [baseVersion: number, settings: AiBudgetSettings, reason: string]
  control: [baseControlVersion: number, stopped: boolean, reason: string]
}>()
const { t, locale } = useI18n()
const settings = ref<AiBudgetSettings>(
  JSON.parse(JSON.stringify(props.budget.settings)) as AiBudgetSettings,
)
const baseVersion = ref(props.budget.version)
const reason = ref('')
const controlReason = ref('')
const baseline = ref(JSON.stringify(props.budget.settings))
const dirty = computed(() => JSON.stringify(settings.value) !== baseline.value)
watch(
  () => props.budget,
  (value) => {
    if (!dirty.value || JSON.stringify(settings.value) === JSON.stringify(value.settings)) {
      settings.value = JSON.parse(JSON.stringify(value.settings)) as AiBudgetSettings
      baseVersion.value = value.version
      baseline.value = JSON.stringify(value.settings)
    }
  },
)
const estimateModel = ref('')
const estimateVersion = ref('')
const estimateCeiling = ref('')
function addEstimate(): void {
  if (!estimateModel.value || !estimateVersion.value || !estimateCeiling.value) return
  settings.value.estimates[estimateModel.value] = {
    version: estimateVersion.value,
    ceiling: estimateCeiling.value,
  }
  estimateModel.value = ''
  estimateVersion.value = ''
  estimateCeiling.value = ''
}
function save(): void {
  emit(
    'save',
    baseVersion.value,
    JSON.parse(JSON.stringify(settings.value)) as AiBudgetSettings,
    reason.value,
  )
}
function control(): void {
  if (
    !window.confirm(t(props.budget.status.control.stopped ? 'ai.resumeConfirm' : 'ai.stopConfirm'))
  )
    return
  emit(
    'control',
    props.budget.status.control.version,
    !props.budget.status.control.stopped,
    controlReason.value,
  )
}
function reset(): void {
  if (dirty.value && !window.confirm(t('ai.discardEdits'))) return
  settings.value = JSON.parse(JSON.stringify(props.budget.settings)) as AiBudgetSettings
  baseVersion.value = props.budget.version
  baseline.value = JSON.stringify(props.budget.settings)
}
</script>

<template>
  <section class="space-y-4">
    <h2 class="text-xl font-semibold">{{ t('ai.budgetTitle') }}</h2>
    <p>{{ t('ai.budgetVersion', { version: budget.version, source: budget.source }) }}</p>
    <p class="font-medium" :class="budget.status.control.stopped ? 'text-danger' : ''">
      {{ t(budget.status.control.stopped ? 'ai.stopped' : 'ai.notStopped') }}
    </p>
    <p>{{ t('ai.controlVersion', { version: budget.status.control.version }) }}</p>
    <p>
      {{ t('ai.controlChanged', { date: formatAiUtc(budget.status.control.changed_at, locale) }) }}
    </p>
    <p v-if="budget.status.control.reason">{{ budget.status.control.reason }}</p>
    <p>{{ t(budget.status.configured ? 'ai.configured' : 'ai.notConfigured') }}</p>
    <ul class="list-inside list-disc">
      <li v-for="warning in budget.status.warnings" :key="warning">
        {{ t(`ai.warnings.${warning}`, warning) }}
      </li>
    </ul>
    <div
      v-for="period in ['daily', 'monthly'] as const"
      :key="period"
      class="rounded-lg border border-line p-3"
    >
      <h3 class="font-medium">{{ t(`ai.${period}`) }} · UTC</h3>
      <p v-if="budget.status[period]">
        {{
          t('ai.exposure', {
            exposure: budget.status[period]?.exposure,
            limit: budget.status[period]?.limit,
            currency: budget.status.currency ?? '',
          })
        }}
      </p>
    </div>
    <p v-if="budget.status.unresolved !== undefined">
      {{ t('ai.unresolved', { value: budget.status.unresolved }) }}
    </p>
    <form class="space-y-3 rounded-xl border border-line bg-white p-4" @submit.prevent="control">
      <p>{{ t('ai.resumeNotice') }}</p>
      <FormField
        v-model="controlReason"
        :label="t('ai.reason')"
        minlength="3"
        maxlength="500"
        required
      />
      <PrimaryButton type="submit" :busy="busy">{{
        t(budget.status.control.stopped ? 'ai.resume' : 'ai.stop')
      }}</PrimaryButton>
    </form>
    <form class="space-y-4 rounded-xl border border-line bg-white p-4" @submit.prevent="save">
      <fieldset :disabled="busy" class="space-y-4">
        <p>{{ t('ai.budgetNotice') }}</p>
        <p v-if="baseVersion !== budget.version" class="text-danger">{{ t('ai.staleBudget') }}</p>
        <label class="flex items-center gap-2"
          ><input v-model="settings.enabled" type="checkbox" />{{ t('ai.budgetEnabled') }}</label
        >
        <label class="block"
          ><span>{{ t('ai.currency') }}</span
          ><input
            v-model="settings.currency"
            class="mt-1 min-h-11 w-full rounded-lg border border-line p-2"
            :required="settings.enabled"
            pattern="[A-Z]{3}"
          /><span class="text-sm text-danger">{{ errors?.['settings.currency']?.[0] }}</span></label
        >
        <label v-for="period in ['daily', 'monthly'] as const" :key="period" class="block"
          ><span>{{ t(`ai.${period}`) }}</span
          ><input
            v-model="settings[period]"
            type="text"
            inputmode="decimal"
            class="mt-1 min-h-11 w-full rounded-lg border border-line p-2"
            :required="settings.enabled"
          /><span class="text-sm text-danger">{{
            errors?.[`settings.${period}`]?.[0]
          }}</span></label
        >
        <fieldset>
          <legend>{{ t('ai.disabledTasks') }}</legend>
          <label v-for="task in taskTypes" :key="task" class="mr-4 inline-flex gap-2"
            ><input v-model="settings.disabled_tasks" type="checkbox" :value="task" />{{
              task
            }}</label
          >
        </fieldset>
        <h3 class="font-semibold">{{ t('ai.estimates') }}</h3>
        <div
          v-for="(estimate, key) in settings.estimates"
          :key="key"
          class="flex flex-wrap items-center gap-2"
        >
          <code>{{ key }}</code
          ><FormField v-model="estimate.version" :label="t('ai.version')" required /><FormField
            v-model="estimate.ceiling"
            :label="t('ai.ceiling')"
            inputmode="decimal"
            required
          /><button
            type="button"
            class="text-danger underline"
            @click="delete settings.estimates[key]"
          >
            {{ t('ai.removeEstimate') }}
          </button>
        </div>
        <div class="flex flex-wrap items-end gap-2">
          <label
            ><span class="block">{{ t('ai.modelKey') }}</span
            ><select v-model="estimateModel" class="min-h-11 rounded-lg border border-line p-2">
              <option value="" disabled>{{ t('ai.choose') }}</option>
              <option v-for="key in modelKeys" :key="key" :value="key">{{ key }}</option>
            </select></label
          ><FormField v-model="estimateVersion" :label="t('ai.version')" /><FormField
            v-model="estimateCeiling"
            :label="t('ai.ceiling')"
            inputmode="decimal"
          /><button type="button" class="min-h-11 px-3 text-brand underline" @click="addEstimate">
            {{ t('ai.addEstimate') }}
          </button>
        </div>
        <FormField
          v-model="reason"
          :label="t('ai.reason')"
          :error="errors?.reason?.[0]"
          minlength="3"
          maxlength="500"
          required
        />
        <PrimaryButton type="submit" :busy="busy">{{ t('ai.saveBudget') }}</PrimaryButton>
        <button type="button" class="ml-4 min-h-11 underline" @click="reset">
          {{ t('ai.useServerBudget') }}
        </button>
      </fieldset>
    </form>
  </section>
</template>
