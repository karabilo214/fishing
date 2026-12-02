<script setup lang="ts">
import { computed, ref } from 'vue'
import { useI18n } from 'vue-i18n'

import type { AiUsage } from '@/api/ai'
import FormField from '@/components/FormField.vue'
import PrimaryButton from '@/components/PrimaryButton.vue'
import { formatAiDecimal } from '@/composables/aiFormat'

const props = defineProps<{ usage: AiUsage | null; busy?: boolean }>()
const emit = defineEmits<{ load: [from: string, until: string] }>()
const { t, locale } = useI18n()
const from = ref('')
const until = ref('')
const task = ref('')
const provider = ref('')
const currency = ref('')
const number = (value: string) => formatAiDecimal(value, locale.value)
const noActivity = computed(() => {
  const report = props.usage
  return (
    report !== null &&
    [
      report.requests,
      report.calls,
      report.costs,
      report.usage,
      report.calls_by_task_provider,
      report.costs_by_task_provider,
      report.usage_by_task_provider,
    ].every((rows) => rows.length === 0)
  )
})
</script>

<template>
  <section class="mt-8 space-y-4">
    <h2 class="text-xl font-semibold">{{ t('ai.usageTitle') }}</h2>
    <p>{{ t('ai.usageNotice') }}</p>
    <form class="flex flex-wrap items-end gap-3" @submit.prevent="emit('load', from, until)">
      <FormField v-model="from" :label="t('ai.fromUtc')" type="date" required />
      <FormField v-model="until" :label="t('ai.untilUtc')" type="date" required />
      <PrimaryButton type="submit" :busy="busy">{{ t('ai.loadUsage') }}</PrimaryButton>
    </form>
    <p v-if="!usage">{{ t('ai.chooseUsagePeriod') }}</p>
    <template v-else>
      <p>{{ usage.from }} — {{ usage.until }} · UTC</p>
      <p v-if="noActivity" role="status" class="rounded-lg border border-line bg-white p-4">
        {{ t('ai.noActivity') }}
      </p>
      <div class="flex flex-wrap gap-3">
        <FormField v-model="task" :label="t('ai.taskFilter')" /><FormField
          v-model="provider"
          :label="t('ai.providerFilter')"
        /><FormField v-model="currency" :label="t('ai.currencyFilter')" />
      </div>
      <h3 class="font-semibold">{{ t('ai.requestCounts') }}</h3>
      <div class="overflow-x-auto">
        <table class="w-full bg-white text-left text-sm">
          <thead>
            <tr>
              <th class="p-3">{{ t('ai.taskType') }}</th>
              <th class="p-3">{{ t('ai.state') }}</th>
              <th class="p-3">{{ t('ai.requests') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="row in usage.requests.filter((row) => !task || row.task_type === task)"
              :key="`${row.task_type}/${row.state}`"
              class="border-t border-line"
            >
              <td class="p-3">{{ row.task_type }}</td>
              <td class="p-3">{{ row.state }}</td>
              <td class="p-3">{{ number(row.requests) }}</td>
            </tr>
          </tbody>
        </table>
      </div>
      <h3 class="font-semibold">{{ t('ai.callCounts') }}</h3>
      <div class="overflow-x-auto">
        <table class="w-full bg-white text-left text-sm">
          <thead>
            <tr>
              <th class="p-3">{{ t('ai.taskType') }}</th>
              <th class="p-3">{{ t('ai.provider') }}</th>
              <th class="p-3">{{ t('ai.state') }}</th>
              <th class="p-3">{{ t('ai.calls') }}</th>
              <th class="p-3">{{ t('ai.unknownCost') }}</th>
              <th class="p-3">{{ t('ai.unknownUsage') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="row in usage.calls_by_task_provider.filter(
                (row) =>
                  (!task || row.task_type === task) && (!provider || row.provider === provider),
              )"
              :key="`${row.task_type}/${row.provider}/${row.state}`"
              class="border-t border-line"
            >
              <td class="p-3">{{ row.task_type }}</td>
              <td class="p-3">{{ row.provider }}</td>
              <td class="p-3">{{ row.state }}</td>
              <td class="p-3">{{ number(row.calls) }}</td>
              <td class="p-3">{{ number(row.unknown_cost_calls) }}</td>
              <td class="p-3">{{ number(row.unknown_usage_calls) }}</td>
            </tr>
          </tbody>
        </table>
      </div>
      <h3 class="font-semibold">{{ t('ai.reportedCosts') }}</h3>
      <div class="overflow-x-auto">
        <table class="w-full bg-white text-left text-sm">
          <thead>
            <tr>
              <th class="p-3">{{ t('ai.taskType') }}</th>
              <th class="p-3">{{ t('ai.provider') }}</th>
              <th class="p-3">{{ t('ai.currency') }}</th>
              <th class="p-3">{{ t('ai.amount') }}</th>
              <th class="p-3">{{ t('ai.calls') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="row in usage.costs_by_task_provider.filter(
                (row) =>
                  (!task || row.task_type === task) &&
                  (!provider || row.provider === provider) &&
                  (!currency || row.currency === currency),
              )"
              :key="`${row.task_type}/${row.provider}/${row.currency}`"
              class="border-t border-line"
            >
              <td class="p-3">{{ row.task_type }}</td>
              <td class="p-3">{{ row.provider }}</td>
              <td class="p-3">{{ row.currency }}</td>
              <td class="p-3">{{ number(row.reported_amount) }}</td>
              <td class="p-3">{{ number(row.reported_calls) }}</td>
            </tr>
          </tbody>
        </table>
      </div>
      <h3 class="font-semibold">{{ t('ai.meterUsage') }}</h3>
      <div class="overflow-x-auto">
        <table class="w-full bg-white text-left text-sm">
          <thead>
            <tr>
              <th class="p-3">{{ t('ai.taskType') }}</th>
              <th class="p-3">{{ t('ai.provider') }}</th>
              <th class="p-3">{{ t('ai.meter') }}</th>
              <th class="p-3">{{ t('ai.unit') }}</th>
              <th class="p-3">{{ t('ai.quantity') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="row in usage.usage_by_task_provider.filter(
                (row) =>
                  (!task || row.task_type === task) && (!provider || row.provider === provider),
              )"
              :key="`${row.task_type}/${row.provider}/${row.meter}/${row.unit}`"
              class="border-t border-line"
            >
              <td class="p-3">{{ row.task_type }}</td>
              <td class="p-3">{{ row.provider }}</td>
              <td class="p-3">{{ row.meter }}</td>
              <td class="p-3">{{ row.unit }}</td>
              <td class="p-3">{{ number(row.quantity) }}</td>
            </tr>
          </tbody>
        </table>
      </div>
    </template>
  </section>
</template>
