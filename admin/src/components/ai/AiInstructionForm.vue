<script setup lang="ts">
import { reactive } from 'vue'
import { useI18n } from 'vue-i18n'

import type { AiInstructionInput } from '@/api/ai'
import FormField from '@/components/FormField.vue'
import PrimaryButton from '@/components/PrimaryButton.vue'

defineProps<{ taskTypes: string[]; busy?: boolean; errors?: Record<string, string[]> }>()
const emit = defineEmits<{ submit: [input: AiInstructionInput] }>()
const { t } = useI18n()
const form = reactive({ task_type: '', version: '', body: '', reason: '' })
</script>

<template>
  <form class="space-y-4" @submit.prevent="emit('submit', { ...form })">
    <fieldset :disabled="busy" class="space-y-4">
      <label class="block"
        ><span class="mb-1 block text-sm font-medium">{{ t('ai.taskType') }}</span
        ><select
          v-model="form.task_type"
          class="min-h-11 w-full rounded-lg border border-line bg-white p-2"
          required
        >
          <option value="" disabled>{{ t('ai.choose') }}</option>
          <option v-for="task in taskTypes" :key="task" :value="task">{{ task }}</option></select
        ><span v-if="errors?.task_type" class="text-sm text-danger">{{
          errors.task_type[0]
        }}</span></label
      >
      <FormField
        v-model="form.version"
        :label="t('ai.version')"
        :error="errors?.version?.[0]"
        required
      />
      <label class="block"
        ><span class="mb-1 block text-sm font-medium">{{ t('ai.instructionBody') }}</span
        ><textarea
          v-model="form.body"
          class="min-h-60 w-full rounded-lg border border-line bg-white p-3 font-mono text-sm"
          required
          :aria-invalid="errors?.body ? 'true' : 'false'"
        /><span v-if="errors?.body" class="text-sm text-danger">{{ errors.body[0] }}</span></label
      >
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
