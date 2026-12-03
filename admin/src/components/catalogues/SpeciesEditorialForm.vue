<script setup lang="ts">
import { reactive } from 'vue'
import { useI18n } from 'vue-i18n'
import { contentLanguages, type ContentLanguage, type SpeciesEditorial } from '@/api/catalogues'
const props = defineProps<{ initial: SpeciesEditorial; disabled?: boolean }>()
const emit = defineEmits<{ change: [value: SpeciesEditorial] }>()
const { t } = useI18n()
const form = reactive(
  Object.fromEntries(
    contentLanguages.map((language) => [
      language,
      {
        inherit: props.initial.names[language] === null,
        names: props.initial.names[language]?.join('\n') ?? '',
        notes: props.initial.notes[language] ?? '',
      },
    ]),
  ) as Record<ContentLanguage, { inherit: boolean; names: string; notes: string }>,
)
function changed() {
  const names = {} as SpeciesEditorial['names'],
    notes = {} as SpeciesEditorial['notes']
  for (const language of contentLanguages) {
    const value = form[language]
    names[language] = value.inherit
      ? null
      : value.names
          .split(/\r?\n/)
          .map((s) => s.trim())
          .filter(Boolean)
    notes[language] = value.notes.trim() || null
  }
  emit('change', { names, notes })
}
</script>
<template>
  <fieldset :disabled="disabled" class="space-y-4">
    <p class="text-sm">{{ t('catalogues.editorialNotice') }}</p>
    <section
      v-for="language in contentLanguages"
      :key="language"
      class="space-y-3 rounded border border-line p-4"
    >
      <h3 class="font-semibold">{{ language.toUpperCase() }}</h3>
      <label class="flex items-center gap-2"
        ><input v-model="form[language].inherit" type="checkbox" @change="changed" />{{
          t('catalogues.inheritNames')
        }}</label
      >
      <label v-if="!form[language].inherit" class="block"
        ><span class="mb-1 block text-sm">{{ t('catalogues.namesPerLine') }}</span
        ><textarea
          v-model="form[language].names"
          rows="3"
          class="w-full rounded border border-line bg-white p-3"
          @input="changed"
        /><span class="block text-sm">{{ t('catalogues.emptyNamesNotice') }}</span></label
      >
      <label class="block"
        ><span class="mb-1 block text-sm">{{ t('catalogues.explanation') }}</span
        ><textarea
          v-model="form[language].notes"
          rows="3"
          class="w-full rounded border border-line bg-white p-3"
          @input="changed"
        />
      </label>
    </section>
  </fieldset>
</template>
