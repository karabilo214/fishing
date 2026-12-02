<script setup lang="ts">
import { reactive } from 'vue'
import { useI18n } from 'vue-i18n'

import type { AiModelInput } from '@/api/ai'
import FormField from '@/components/FormField.vue'
import PrimaryButton from '@/components/PrimaryButton.vue'

const props = defineProps<{
  providers: string[]
  busy?: boolean
  errors?: Record<string, string[]>
}>()
const emit = defineEmits<{ submit: [input: AiModelInput] }>()
const { t } = useI18n()
const form = reactive({
  key: '',
  provider: '',
  remote_model: '',
  images: '',
  max_output_tokens: '',
  reason: '',
})
function submit(): void {
  if (!['yes', 'no'].includes(form.images)) return
  const maxOutput = Number(form.max_output_tokens)
  if (!Number.isInteger(maxOutput) || maxOutput <= 0) return
  emit('submit', {
    key: form.key,
    provider: form.provider,
    remote_model: form.remote_model,
    accepts_images: form.images === 'yes',
    max_output_tokens: maxOutput,
    reason: form.reason,
  })
}
</script>

<template>
  <form class="space-y-4" @submit.prevent="submit">
    <fieldset :disabled="busy" class="space-y-4">
      <FormField
        v-model="form.key"
        :label="t('ai.modelKey')"
        :error="props.errors?.key?.[0]"
        required
      />
      <label class="block"
        ><span class="mb-1 block text-sm font-medium">{{ t('ai.provider') }}</span>
        <select
          v-model="form.provider"
          class="min-h-11 w-full rounded-lg border border-line bg-white p-2"
          required
        >
          <option value="" disabled>{{ t('ai.choose') }}</option>
          <option v-for="provider in providers" :key="provider" :value="provider">
            {{ provider }}
          </option></select
        ><span v-if="props.errors?.provider" class="text-sm text-danger">{{
          props.errors.provider[0]
        }}</span>
      </label>
      <FormField
        v-model="form.remote_model"
        :label="t('ai.remoteModel')"
        :error="props.errors?.remote_model?.[0]"
        required
      />
      <label class="block"
        ><span class="mb-1 block text-sm font-medium">{{ t('ai.images') }}</span>
        <select
          v-model="form.images"
          class="min-h-11 w-full rounded-lg border border-line bg-white p-2"
          required
        >
          <option value="" disabled>{{ t('ai.choose') }}</option>
          <option value="yes">{{ t('ai.yes') }}</option>
          <option value="no">{{ t('ai.no') }}</option>
        </select>
      </label>
      <FormField
        v-model="form.max_output_tokens"
        :label="t('ai.maxOutput')"
        :error="props.errors?.max_output_tokens?.[0]"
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
