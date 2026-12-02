<script setup lang="ts">
import { computed, reactive, watch } from 'vue'
import { useI18n } from 'vue-i18n'

import type { AiMetadata, AiTaskInput } from '@/api/ai'
import FormField from '@/components/FormField.vue'
import PrimaryButton from '@/components/PrimaryButton.vue'

const props = defineProps<{
  taskTypes: string[]
  modelKeys: string[]
  instructions: { task_type: string; version: string }[]
  contracts: AiMetadata['contracts']
  busy?: boolean
  errors?: Record<string, string[]>
}>()
const emit = defineEmits<{ submit: [input: AiTaskInput] }>()
const { t } = useI18n()
const form = reactive({
  task_type: '',
  version: '',
  model_key: '',
  instruction_version: '',
  input_contract_version: '',
  output_contract_version: '',
  max_output_tokens: '',
  reason: '',
})
const selectedContracts = computed(() =>
  props.contracts.find((item) => item.task_type === form.task_type),
)
const instructions = computed(() =>
  props.instructions.filter((item) => item.task_type === form.task_type),
)
watch(
  () => form.task_type,
  () => {
    form.instruction_version = ''
    form.input_contract_version = ''
    form.output_contract_version = ''
  },
)
function submit(): void {
  const maxOutput = Number(form.max_output_tokens)
  if (!Number.isInteger(maxOutput) || maxOutput <= 0) return
  emit('submit', { ...form, max_output_tokens: maxOutput })
}
</script>

<template>
  <form class="space-y-4" @submit.prevent="submit">
    <fieldset :disabled="busy" class="space-y-4">
      <label class="block"
        ><span class="mb-1 block text-sm font-medium">{{ t('ai.taskType') }}</span
        ><select
          v-model="form.task_type"
          class="min-h-11 w-full rounded-lg border border-line bg-white p-2"
          required
        >
          <option value="" disabled>{{ t('ai.choose') }}</option>
          <option v-for="task in taskTypes" :key="task" :value="task">{{ task }}</option>
        </select></label
      >
      <FormField
        v-model="form.version"
        :label="t('ai.version')"
        :error="errors?.version?.[0]"
        required
      />
      <label
        v-for="field in [
          'model_key',
          'instruction_version',
          'input_contract_version',
          'output_contract_version',
        ] as const"
        :key="field"
        class="block"
        ><span class="mb-1 block text-sm font-medium">{{
          t(
            {
              model_key: 'ai.modelKey',
              instruction_version: 'ai.instructionVersion',
              input_contract_version: 'ai.inputContract',
              output_contract_version: 'ai.outputContract',
            }[field],
          )
        }}</span>
        <select
          v-model="form[field]"
          class="min-h-11 w-full rounded-lg border border-line bg-white p-2"
          required
        >
          <option value="" disabled>{{ t('ai.choose') }}</option>
          <option
            v-for="value in field === 'model_key'
              ? modelKeys
              : field === 'instruction_version'
                ? instructions.map((item) => item.version)
                : field === 'input_contract_version'
                  ? (selectedContracts?.input_versions ?? [])
                  : (selectedContracts?.output_versions ?? [])"
            :key="value"
            :value="value"
          >
            {{ value }}
          </option></select
        ><span v-if="errors?.[field]" class="text-sm text-danger">{{ errors[field]?.[0] }}</span>
      </label>
      <FormField
        v-model="form.max_output_tokens"
        :label="t('ai.maxOutput')"
        :error="errors?.max_output_tokens?.[0]"
        type="number"
        min="1"
        step="1"
        required
      />
      <FormField
        v-model="form.reason"
        :label="t('ai.reason')"
        :error="errors?.reason?.[0]"
        minlength="3"
        maxlength="500"
        required
      />
      <PrimaryButton type="submit" :busy="busy">{{ t('ai.register') }}</PrimaryButton>
    </fieldset>
  </form>
</template>
