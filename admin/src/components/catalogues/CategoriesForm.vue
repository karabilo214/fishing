<script setup lang="ts">
import { ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { contentLanguages, type TackleCategory } from '@/api/catalogues'
const props = defineProps<{ initial: TackleCategory[]; disabled?: boolean }>()
const emit = defineEmits<{ change: [payload: { categories: TackleCategory[] }] }>()
const { t } = useI18n()
const categories = ref(props.initial.map((c) => ({ ...c, labels: { ...c.labels } })))
function change() {
  emit('change', { categories: categories.value.map((c) => ({ ...c, labels: { ...c.labels } })) })
}
</script>
<template>
  <fieldset :disabled="disabled" class="space-y-4">
    <p class="text-sm">{{ t('catalogues.categoriesNotice') }}</p>
    <section
      v-for="category in categories"
      :key="category.id"
      class="space-y-3 rounded border border-line p-4"
    >
      <h3 class="font-semibold">{{ category.id }}</h3>
      <label class="block"
        ><span class="mb-1 block text-sm">{{ t('catalogues.position') }}</span
        ><input
          v-model.number="category.position"
          type="number"
          step="1"
          required
          class="min-h-11 rounded border border-line p-2"
          @input="change" /></label
      ><label v-for="language in contentLanguages" :key="language" class="block"
        ><span class="mb-1 block text-sm"
          >{{ t('catalogues.localName') }} · {{ language.toUpperCase() }}</span
        ><input
          v-model="category.labels[language]"
          required
          class="min-h-11 w-full rounded border border-line p-2"
          @input="change"
      /></label>
    </section>
  </fieldset>
</template>
