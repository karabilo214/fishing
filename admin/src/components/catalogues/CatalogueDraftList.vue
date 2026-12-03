<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import type { CatalogueDraft } from '@/api/catalogues'
import { formatDateTime } from '@/composables/format'
defineProps<{ drafts: CatalogueDraft[]; busy: boolean; more: boolean }>()
const emit = defineEmits<{ select: [draft: CatalogueDraft]; more: [] }>()
const { t, locale } = useI18n()
</script>
<template>
  <section class="space-y-3">
    <h2 class="text-lg font-semibold">{{ t('catalogues.draftHistory') }}</h2>
    <p v-if="!drafts.length && !busy">{{ t('catalogues.empty') }}</p>
    <button
      v-for="draft in drafts"
      :key="draft.id"
      type="button"
      class="block w-full rounded border border-line bg-white p-3 text-left"
      :disabled="busy"
      @click="emit('select', draft)"
    >
      <span class="font-semibold"
        >{{ t(`catalogues.status.${draft.status}`) }} · {{ draft.scope_id ?? draft.kind }}</span
      ><span class="block text-sm"
        >{{ t('catalogues.revision') }} {{ draft.version }} ·
        {{ formatDateTime(draft.updated_at, locale) }}</span
      >
    </button>
    <button
      v-if="more"
      type="button"
      class="min-h-11 rounded border border-line px-4"
      :disabled="busy"
      @click="emit('more')"
    >
      {{ t('catalogues.more') }}
    </button>
  </section>
</template>
