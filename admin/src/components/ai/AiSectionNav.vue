<script setup lang="ts">
import { useI18n } from 'vue-i18n'

export type AiSection = 'models' | 'instructions' | 'tasks' | 'costs'
const active = defineModel<AiSection>({ required: true })
const { t } = useI18n()
const sections: AiSection[] = ['models', 'instructions', 'tasks', 'costs']
</script>

<template>
  <nav :aria-label="t('ai.sectionsLabel')" class="mb-6 flex flex-wrap gap-2">
    <button
      v-for="section in sections"
      :key="section"
      type="button"
      class="min-h-11 rounded-lg border border-line px-4 py-2"
      :class="active === section ? 'bg-night text-white' : 'bg-white'"
      :aria-pressed="active === section"
      @click="active = section"
    >
      {{ t(`ai.sections.${section}`) }}
    </button>
  </nav>
</template>
