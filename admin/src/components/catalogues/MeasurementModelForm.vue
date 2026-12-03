<script setup lang="ts">
import { reactive } from 'vue'
import { useI18n } from 'vue-i18n'
import { cloneCatalogue, type CatalogueMetadata, type MeasurementPayload } from '@/api/catalogues'
const props = defineProps<{
  initial: MeasurementPayload
  metadata: CatalogueMetadata
  disabled?: boolean
  speciesName?: { id: string; scientificName: string } | null
}>()
const emit = defineEmits<{
  change: [value: MeasurementPayload]
  chooseSpecies: []
  validity: [valid: boolean]
}>()
const { t } = useI18n()
const form = reactive(cloneCatalogue(props.initial))
const coefficients = ['a', 'b', 'length_min', 'length_max'] as const
const contextText = ['country_code', 'region', 'stock_code', 'sex', 'life_stage', 'method'] as const
const contextInteger = ['year_start', 'year_end', 'sample_size'] as const
const citationKeys = [
  'text',
  'url',
  'reference_id',
  'provider',
  'snapshot',
  'record_id',
  'sha256',
  'licence',
  'attribution',
] as const
function text(event: Event): string | null {
  return (event.target as HTMLInputElement).value.trim() || null
}
function coefficientInput(key: (typeof coefficients)[number], event: Event) {
  form[key] = text(event)
  change()
}
function contextInput(key: (typeof contextText)[number], event: Event) {
  form.context[key] = text(event)
  change()
}
type IntegerField = (typeof contextInteger)[number]
const integerRaw = reactive(
  Object.fromEntries(
    contextInteger.map((key) => [key, props.initial.context[key]?.toString() ?? '']),
  ) as Record<IntegerField, string>,
)
const integerErrors = reactive(
  Object.fromEntries(contextInteger.map((key) => [key, false])) as Record<IntegerField, boolean>,
)
function integerInput(key: IntegerField, event: Event) {
  const input = event.target as HTMLInputElement
  integerRaw[key] = input.value
  const value = input.value.trim()
  const parsed = value === '' ? null : Number(value)
  const valid = value === '' || Number.isSafeInteger(parsed)
  integerErrors[key] = !valid
  input.setCustomValidity(valid ? '' : t('catalogues.integerError'))
  emit('validity', !Object.values(integerErrors).some(Boolean))
  if (!valid) return
  form.context[key] = parsed
  change()
}
function citationInput(key: (typeof citationKeys)[number], event: Event) {
  form.citation[key] = text(event)
  change()
}
function change() {
  emit('change', cloneCatalogue(form))
}
</script>
<template>
  <fieldset :disabled="disabled" class="space-y-4">
    <p class="text-sm">{{ t('catalogues.modelNotice') }}</p>
    <div>
      <span class="block text-sm">{{ t('catalogues.speciesId') }}</span>
      <p v-if="speciesName?.id === form.species_id" class="font-semibold italic">
        {{ speciesName?.scientificName }}
      </p>
      <code class="break-all">{{ form.species_id ?? t('catalogues.unknown') }}</code
      ><button
        type="button"
        class="ml-3 min-h-11 rounded border border-line px-3"
        @click="emit('chooseSpecies')"
      >
        {{ t('catalogues.chooseSpecies') }}
      </button>
    </div>
    <label v-for="key in coefficients" :key="key" class="block"
      ><span class="mb-1 block text-sm">{{ t(`catalogues.modelFields.${key}`) }}</span
      ><input
        :value="form[key] ?? ''"
        type="text"
        inputmode="decimal"
        class="min-h-11 w-full rounded border border-line p-2"
        @input="coefficientInput(key, $event)"
    /></label>
    <label class="block"
      ><span class="mb-1 block text-sm">{{ t('catalogues.lengthUnit') }}</span
      ><select
        v-model="form.source_length_unit"
        class="min-h-11 rounded border border-line p-2"
        @change="change"
      >
        <option :value="null">{{ t('catalogues.unknown') }}</option>
        <option v-for="unit in metadata.source_length_units" :key="unit" :value="unit">
          {{ unit }}
        </option>
      </select></label
    >
    <label class="block"
      ><span class="mb-1 block text-sm">{{ t('catalogues.massUnit') }}</span
      ><select
        v-model="form.source_mass_unit"
        class="min-h-11 rounded border border-line p-2"
        @change="change"
      >
        <option :value="null">{{ t('catalogues.unknown') }}</option>
        <option v-for="unit in metadata.source_mass_units" :key="unit" :value="unit">
          {{ unit }}
        </option>
      </select></label
    >
    <label class="block"
      ><span class="mb-1 block text-sm">{{ t('catalogues.lengthType') }}</span
      ><select
        v-model="form.length_type"
        class="min-h-11 rounded border border-line p-2"
        @change="change"
      >
        <option :value="null">{{ t('catalogues.unknown') }}</option>
        <option v-for="type in metadata.length_types" :key="type" :value="type">{{ type }}</option>
      </select></label
    >
    <h3 class="font-semibold">{{ t('catalogues.context') }}</h3>
    <p class="text-sm">{{ t('catalogues.unknownContext') }}</p>
    <label v-for="key in contextText" :key="key" class="block"
      ><span class="mb-1 block text-sm">{{ t(`catalogues.contextFields.${key}`) }}</span
      ><input
        :value="form.context[key] ?? ''"
        class="min-h-11 w-full rounded border border-line p-2"
        @input="contextInput(key, $event)"
    /></label>
    <label v-for="key in contextInteger" :key="key" class="block"
      ><span class="mb-1 block text-sm">{{ t(`catalogues.contextFields.${key}`) }}</span
      ><input
        :value="integerRaw[key]"
        type="text"
        inputmode="numeric"
        :aria-invalid="integerErrors[key] ? true : undefined"
        class="min-h-11 w-full rounded border border-line p-2"
        @input="integerInput(key, $event)"
      /><span v-if="integerErrors[key]" role="alert" class="mt-1 block text-sm text-danger">{{
        t('catalogues.integerError')
      }}</span></label
    >
    <h3 class="font-semibold">{{ t('catalogues.citation') }}</h3>
    <label v-for="key in citationKeys" :key="key" class="block"
      ><span class="mb-1 block text-sm">{{ t(`catalogues.citationFields.${key}`) }}</span
      ><textarea
        :value="form.citation[key] ?? ''"
        rows="2"
        class="w-full rounded border border-line p-2"
        @input="citationInput(key, $event)"
      />
    </label>
  </fieldset>
</template>
