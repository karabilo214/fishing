<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import type { PublishedMeasurement } from '@/api/catalogues'
import { formatDateTime } from '@/composables/format'
defineProps<{ model: PublishedMeasurement }>()
const { t, locale } = useI18n()
const coefficients = ['a', 'b', 'length_min', 'length_max'] as const
</script>
<template>
  <article class="space-y-4 rounded border border-line bg-white p-4">
    <p class="break-all">
      {{ model.published_version }} · {{ formatDateTime(model.published_at, locale) }}
    </p>
    <p class="text-sm">{{ t('catalogues.modelNotice') }}</p>
    <dl class="grid gap-3 sm:grid-cols-2">
      <div>
        <dt class="text-sm">{{ t('catalogues.speciesId') }}</dt>
        <dd>
          <span v-if="model.species_scientific_name" class="block italic">{{
            model.species_scientific_name
          }}</span
          ><code class="break-all">{{ model.payload.species_id }}</code>
        </dd>
      </div>
      <div v-for="key in coefficients" :key="key">
        <dt class="text-sm">{{ t(`catalogues.modelFields.${key}`) }}</dt>
        <dd class="break-words">{{ model.payload[key] ?? t('catalogues.unknown') }}</dd>
      </div>
      <div>
        <dt class="text-sm">{{ t('catalogues.lengthUnit') }}</dt>
        <dd>{{ model.payload.source_length_unit ?? t('catalogues.unknown') }}</dd>
      </div>
      <div>
        <dt class="text-sm">{{ t('catalogues.massUnit') }}</dt>
        <dd>{{ model.payload.source_mass_unit ?? t('catalogues.unknown') }}</dd>
      </div>
      <div>
        <dt class="text-sm">{{ t('catalogues.lengthType') }}</dt>
        <dd>{{ model.payload.length_type ?? t('catalogues.unknown') }}</dd>
      </div>
    </dl>
    <h3 class="font-semibold">{{ t('catalogues.context') }}</h3>
    <p class="text-sm">{{ t('catalogues.unknownContext') }}</p>
    <dl class="grid gap-3 sm:grid-cols-2">
      <div v-for="(value, key) in model.payload.context" :key="key">
        <dt class="text-sm">{{ t(`catalogues.contextFields.${key}`) }}</dt>
        <dd class="break-words">{{ value ?? t('catalogues.unknown') }}</dd>
      </div>
    </dl>
    <h3 class="font-semibold">{{ t('catalogues.citation') }}</h3>
    <dl class="space-y-3">
      <div v-for="(value, key) in model.payload.citation" :key="key">
        <dt class="text-sm">{{ t(`catalogues.citationFields.${key}`) }}</dt>
        <dd class="whitespace-pre-wrap break-words">{{ value ?? t('catalogues.unknown') }}</dd>
      </div>
    </dl>
    <details>
      <summary class="cursor-pointer">{{ t('catalogues.normalized') }}</summary>
      <p class="text-sm">{{ t('catalogues.normalizedNotice') }}</p>
      <p class="break-words">{{ model.normalized.formula }}</p>
      <code class="break-all text-xs">{{ model.normalized.method }}</code>
      <p class="break-all">a={{ model.normalized.a_kg_m_power }} · b={{ model.normalized.b }}</p>
      <p>{{ model.normalized.length_min_m }}–{{ model.normalized.length_max_m }} m</p>
    </details>
  </article>
</template>
