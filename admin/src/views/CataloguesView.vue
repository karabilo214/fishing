<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import {
  cataloguesApi,
  cloneCatalogue,
  emptyMeasurement,
  type CatalogueDraft,
  type CatalogueKind,
  type CatalogueMetadata,
  type CatalogueSpecies,
  type CategoryCatalogue,
  type MeasurementPayload,
  type PublishedMeasurement,
  type SpeciesEditorial,
  type TackleCategory,
} from '@/api/catalogues'
import { ApiError } from '@/api/http'
import CategoriesForm from '@/components/catalogues/CategoriesForm.vue'
import CatalogueDraftList from '@/components/catalogues/CatalogueDraftList.vue'
import CatalogueDialog from '@/components/catalogues/CatalogueDialog.vue'
import MeasurementModelForm from '@/components/catalogues/MeasurementModelForm.vue'
import PublishedMeasurementDetails from '@/components/catalogues/PublishedMeasurementDetails.vue'
import SpeciesEditorialForm from '@/components/catalogues/SpeciesEditorialForm.vue'
import SpeciesProvenance from '@/components/catalogues/SpeciesProvenance.vue'
import ErrorBanner from '@/components/ErrorBanner.vue'
import FormField from '@/components/FormField.vue'
import PrimaryButton from '@/components/PrimaryButton.vue'
import { useErrorMessage } from '@/composables/useErrorMessage'
import { useAuthStore } from '@/stores/auth'
const auth = useAuthStore(),
  { t, locale } = useI18n(),
  errorMessage = useErrorMessage()
const roleAllowed = computed(
  () => auth.admin?.roles.some((r) => r === 'super_admin' || r === 'data_manager') ?? false,
)
const allowed = computed(() => roleAllowed.value && auth.can('catalogues.view'))
const manageable = computed(() => allowed.value && auth.can('catalogues.manage'))
const section = ref<CatalogueKind>('species'),
  metadata = ref<CatalogueMetadata | null>(null)
const species = ref<CatalogueSpecies[]>([]),
  sourceVersion = ref<string | undefined>(),
  speciesNext = ref<string | null>(null),
  query = ref(''),
  submittedQuery = ref(''),
  selectedSpecies = ref<CatalogueSpecies | null>(null)
const categories = ref<CategoryCatalogue | null>(null),
  models = ref<PublishedMeasurement[]>([]),
  modelsNext = ref<string | null>(null),
  selectedModel = ref<PublishedMeasurement | null>(null),
  versions = ref<PublishedMeasurement[]>([]),
  versionsNext = ref<string | null>(null)
const drafts = ref<CatalogueDraft[]>([]),
  draftNext = ref<string | null>(null),
  draft = ref<CatalogueDraft | null>(null)
const modelSpeciesName = ref<{ id: string; scientificName: string } | null>(null)
const editorValid = ref(true)
const editing = ref(false),
  payload = ref<Record<string, unknown>>({}),
  baseline = ref(''),
  editorKey = ref(0),
  reason = ref(''),
  publishReason = ref(''),
  publishOpen = ref(false),
  reviewed = ref(false),
  conflict = ref(false),
  error = ref<string | null>(null),
  fields = ref<Record<string, string[]>>({}),
  success = ref<string | null>(null),
  busy = ref(false)
const pickerSubmittedQuery = ref('')
const pickerOpen = ref(false),
  pickerQuery = ref(''),
  pickerResults = ref<CatalogueSpecies[]>([]),
  pickerSource = ref<string | undefined>(),
  pickerNext = ref<string | null>(null)
const dirty = computed(
  () => editing.value && (!editorValid.value || JSON.stringify(payload.value) !== baseline.value),
)
let generation = 0,
  disposed = false
function valid(session: typeof auth.admin, version: number) {
  return !disposed && allowed.value && session === auth.admin && generation === version
}
function resetEditor() {
  editorValid.value = true
  modelSpeciesName.value = null
  draft.value = null
  editing.value = false
  payload.value = {}
  baseline.value = ''
  reason.value = ''
  publishReason.value = ''
  publishOpen.value = false
  reviewed.value = false
  conflict.value = false
  editorKey.value++
}
function clear() {
  generation++
  busy.value = false
  metadata.value = null
  species.value = []
  sourceVersion.value = undefined
  query.value = ''
  submittedQuery.value = ''
  pickerQuery.value = ''
  pickerSubmittedQuery.value = ''
  pickerSource.value = undefined
  pickerNext.value = null
  versionsNext.value = null
  speciesNext.value = null
  selectedSpecies.value = null
  models.value = []
  modelsNext.value = null
  selectedModel.value = null
  versions.value = []
  categories.value = null
  drafts.value = []
  draftNext.value = null
  pickerOpen.value = false
  pickerResults.value = []
  error.value = null
  fields.value = {}
  success.value = null
  resetEditor()
}
async function action(fn: (isCurrent: () => boolean) => Promise<void>) {
  if (busy.value || !allowed.value) return
  const session = auth.admin,
    version = generation
  busy.value = true
  error.value = null
  fields.value = {}
  success.value = null
  try {
    await fn(() => valid(session, version))
  } catch (e) {
    if (valid(session, version)) {
      if (e instanceof ApiError && e.status === 409) {
        conflict.value = true
        error.value = t('catalogues.conflict')
      } else error.value = errorMessage(e)
      if (e instanceof ApiError) fields.value = e.errors
    }
  } finally {
    if (valid(session, version)) busy.value = false
  }
}
async function reloadCatalogue() {
  if (!canLeave()) return
  resetEditor()
  selectedSpecies.value = null
  selectedModel.value = null
  versions.value = []
  sourceVersion.value = undefined
  await load()
}
async function readSpecies(append = false) {
  const response = await cataloguesApi.species({
    source_version: sourceVersion.value,
    q: submittedQuery.value,
    after: append ? (speciesNext.value ?? undefined) : undefined,
    limit: 50,
  })
  return response
}
async function load() {
  await action(async (current) => {
    const info = await cataloguesApi.metadata()
    if (!current()) return
    metadata.value = info
    await loadSection(current)
  })
}
async function loadSection(current: () => boolean) {
  const history = await cataloguesApi.drafts(section.value)
  if (!current()) return
  drafts.value = history.data
  draftNext.value = history.meta.next_after
  if (section.value === 'species') {
    const result = await readSpecies()
    if (!current()) return
    species.value = result.data
    sourceVersion.value = result.meta.source_version
    speciesNext.value = result.meta.next_after
  } else if (section.value === 'tackle_categories') {
    const result = await cataloguesApi.categories()
    if (current()) categories.value = result
  } else {
    const result = await cataloguesApi.models()
    if (current()) {
      models.value = result.data
      modelsNext.value = result.meta.next_after
    }
  }
}
watch(
  () => [auth.admin, allowed.value, manageable.value],
  () => {
    clear()
    if (allowed.value) void load()
  },
)
onMounted(() => {
  if (allowed.value) void load()
})
onUnmounted(() => {
  disposed = true
  clear()
})
function canLeave() {
  if (dirty.value) {
    error.value = t('catalogues.unsaved')
    return false
  }
  return true
}
async function changeSection(kind: CatalogueKind) {
  if (busy.value || !canLeave()) return
  resetEditor()
  selectedSpecies.value = null
  selectedModel.value = null
  versions.value = []
  section.value = kind
  await action(loadSection)
}
function startEditor(value: Record<string, unknown>, existing: CatalogueDraft | null = null) {
  editorValid.value = true
  draft.value = existing
  if (modelSpeciesName.value?.id !== value.species_id) modelSpeciesName.value = null
  payload.value = cloneCatalogue(value)
  baseline.value = JSON.stringify(payload.value)
  editing.value = true
  editorKey.value++
  reason.value = ''
  conflict.value = false
  fields.value = {}
}
async function search(append = false) {
  if (!append && !canLeave()) return
  await action(async (current) => {
    if (!append) submittedQuery.value = query.value.trim()
    const result = await readSpecies(append)
    if (current()) {
      species.value = append ? [...species.value, ...result.data] : result.data
      sourceVersion.value = result.meta.source_version
      speciesNext.value = result.meta.next_after
      if (!append) {
        selectedSpecies.value = null
        resetEditor()
      }
    }
  })
}
async function openSpecies(item: CatalogueSpecies) {
  if (!canLeave()) return
  await action(async (current) => {
    const value = await cataloguesApi.speciesDetail(item.id, sourceVersion.value)
    if (current()) {
      selectedSpecies.value = value
      resetEditor()
    }
  })
}
async function resolveDraftSpeciesName(value: CatalogueDraft, current: () => boolean) {
  const id = value.payload.species_id
  if (value.kind !== 'measurement_model' || typeof id !== 'string' || !value.source_version)
    return null
  try {
    const detail = await cataloguesApi.speciesDetail(id, value.source_version)
    return current() && detail.id === id && detail.source_version === value.source_version
      ? { id, scientificName: detail.scientific_name }
      : null
  } catch (e) {
    if (current()) error.value = errorMessage(e)
    return null
  }
}
async function openDraft(item: CatalogueDraft) {
  if (!canLeave()) return
  await action(async (current) => {
    const value = await cataloguesApi.draft(item.id)
    if (!current()) return
    if (value.kind === 'species' && value.scope_id) {
      const detail = await cataloguesApi.speciesDetail(
        value.scope_id,
        value.source_version ?? undefined,
      )
      if (!current()) return
      selectedSpecies.value = detail
    }
    const name = await resolveDraftSpeciesName(value, current)
    if (!current()) return
    startEditor(value.payload, value)
    modelSpeciesName.value = name
  })
}
async function moreDrafts() {
  await action(async (current) => {
    const result = await cataloguesApi.drafts(section.value, draftNext.value ?? undefined)
    if (current()) {
      drafts.value.push(
        ...result.data.filter((d) => !drafts.value.some((existing) => existing.id === d.id)),
      )
      draftNext.value = result.meta.next_after
    }
  })
}
async function openModel(model: PublishedMeasurement) {
  if (!canLeave()) return
  await action(async (current) => {
    const result = await cataloguesApi.modelVersions(model.id)
    if (current()) {
      selectedModel.value = model
      versions.value = result.data
      versionsNext.value = result.meta.next_after
      resetEditor()
    }
  })
}
async function moreModels() {
  await action(async (current) => {
    const result = await cataloguesApi.models(modelsNext.value ?? undefined)
    if (current()) {
      models.value.push(...result.data)
      modelsNext.value = result.meta.next_after
    }
  })
}
async function moreVersions() {
  if (!selectedModel.value) return
  const id = selectedModel.value.id
  await action(async (current) => {
    const result = await cataloguesApi.modelVersions(id, versionsNext.value ?? undefined)
    if (current()) {
      versions.value.push(...result.data)
      versionsNext.value = result.meta.next_after
    }
  })
}
function newModel() {
  selectedModel.value = null
  editModel()
}
function openPublish() {
  publishOpen.value = true
  publishReason.value = ''
  reviewed.value = false
}
function openPicker() {
  pickerOpen.value = true
  pickerResults.value = []
  pickerSource.value = undefined
  pickerQuery.value = ''
  pickerSubmittedQuery.value = ''
}
function editSpecies() {
  if (selectedSpecies.value && manageable.value)
    startEditor(selectedSpecies.value.editorial as unknown as Record<string, unknown>)
}
function editCategories() {
  if (categories.value && manageable.value) startEditor({ categories: categories.value.categories })
}
function editModel() {
  if (!manageable.value) return
  startEditor(
    (selectedModel.value?.payload ?? emptyMeasurement()) as unknown as Record<string, unknown>,
  )
  const model = selectedModel.value
  modelSpeciesName.value =
    model?.payload.species_id && model.species_scientific_name
      ? { id: model.payload.species_id, scientificName: model.species_scientific_name }
      : null
}
async function save() {
  if (!manageable.value || conflict.value || !editorValid.value) return
  await action(async (current) => {
    let result: CatalogueDraft
    if (draft.value)
      result = await cataloguesApi.updateDraft(
        draft.value.id,
        draft.value.version,
        payload.value,
        reason.value,
      )
    else if (section.value === 'species' && selectedSpecies.value) {
      result = await cataloguesApi.createSpeciesDraft(selectedSpecies.value.id, {
        source_version: selectedSpecies.value.source_version,
        base_active_version: selectedSpecies.value.editorial_version,
        payload: payload.value as unknown as SpeciesEditorial,
        reason: reason.value,
      })
    } else if (section.value === 'tackle_categories') {
      if (!categories.value) throw new Error('Missing category context')
      result = await cataloguesApi.createCategoriesDraft(
        categories.value.version,
        payload.value as unknown as { categories: TackleCategory[] },
        reason.value,
      )
    } else if (selectedModel.value) {
      result = await cataloguesApi.reviseModel(
        selectedModel.value.id,
        selectedModel.value.published_version,
        payload.value as unknown as MeasurementPayload,
        reason.value,
      )
    } else
      result = await cataloguesApi.createModelDraft(
        payload.value as unknown as MeasurementPayload,
        reason.value,
      )
    if (current()) {
      startEditor(result.payload, result)
      success.value = t('catalogues.saved')
      drafts.value = [result, ...drafts.value.filter((d) => d.id !== result.id)]
    }
  })
}
async function publish() {
  if (!manageable.value || !draft.value || dirty.value || !reviewed.value || conflict.value) return
  const existing = draft.value
  await action(async (current) => {
    const result = await cataloguesApi.publish(existing, publishReason.value)
    if (current()) {
      publishOpen.value = false
      startEditor(result.payload, result)
      success.value = t('catalogues.published')
      drafts.value = [result, ...drafts.value.filter((d) => d.id !== result.id)]
      const nextMetadata = await cataloguesApi.metadata()
      if (!current()) return
      metadata.value = nextMetadata
      if (section.value === 'tackle_categories') {
        const next = await cataloguesApi.categories()
        if (current()) categories.value = next
      } else if (section.value === 'measurement_model') {
        const next = await cataloguesApi.models()
        if (!current()) return
        models.value = next.data
        modelsNext.value = next.meta.next_after
        selectedModel.value = null
        versions.value = []
        versionsNext.value = null
        if (result.scope_id) {
          const history = await cataloguesApi.modelVersions(result.scope_id)
          if (!current()) return
          versions.value = history.data
          versionsNext.value = history.meta.next_after
          selectedModel.value =
            history.data.find((v) => v.published_version === result.published_version) ??
            next.data.find((v) => v.id === result.scope_id) ??
            null
        }
      } else if (selectedSpecies.value) {
        const next = await cataloguesApi.speciesDetail(
          selectedSpecies.value.id,
          selectedSpecies.value.source_version,
        )
        if (current()) selectedSpecies.value = next
      }
    }
  })
}
async function reloadEditor() {
  if (!editing.value) return
  if (draft.value) {
    const existing = draft.value
    await action(async (current) => {
      const value = await cataloguesApi.draft(existing.id)
      const name = await resolveDraftSpeciesName(value, current)
      if (current()) {
        startEditor(value.payload, value)
        modelSpeciesName.value = name
      }
    })
  } else if (section.value === 'species' && selectedSpecies.value) {
    const id = selectedSpecies.value.id
    await action(async (current) => {
      const value = await cataloguesApi.speciesDetail(id, sourceVersion.value)
      if (current()) {
        selectedSpecies.value = value
        startEditor(value.editorial as unknown as Record<string, unknown>)
      }
    })
  } else {
    resetEditor()
    await load()
  }
}
async function pickerSearch(append = false) {
  if (!append) pickerSubmittedQuery.value = pickerQuery.value.trim()
  await action(async (current) => {
    const result = await cataloguesApi.species({
      q: pickerSubmittedQuery.value,
      source_version: pickerSource.value,
      after: append ? (pickerNext.value ?? undefined) : undefined,
      limit: 50,
    })
    if (current() && pickerOpen.value) {
      pickerResults.value = append ? [...pickerResults.value, ...result.data] : result.data
      pickerSource.value = result.meta.source_version
      pickerNext.value = result.meta.next_after
    }
  })
}
function chooseSpecies(value: CatalogueSpecies) {
  modelSpeciesName.value = { id: value.id, scientificName: value.scientific_name }
  payload.value = { ...payload.value, species_id: value.id }
  editorKey.value++
  pickerOpen.value = false
}
function localName(item: CatalogueSpecies) {
  const code = locale.value === 'ru' ? 'ru' : 'en'
  const explicit = item.editorial.names[code]
  return (
    (explicit === null
      ? item.aliases.filter((a) => a.language === code).map((a) => a.name)
      : explicit
    ).join(' / ') || item.scientific_name
  )
}
const typedEditorial = computed(() => payload.value as unknown as SpeciesEditorial),
  typedModel = computed(() => payload.value as unknown as MeasurementPayload),
  typedCategories = computed(() => (payload.value.categories ?? []) as TackleCategory[])
</script>
<template>
  <template v-if="allowed"
    ><h1 class="mb-2 text-2xl font-bold">{{ t('catalogues.title') }}</h1>
    <p class="mb-4 text-sm">{{ t('catalogues.notice') }}</p>
    <nav class="mb-4 flex flex-wrap gap-2" :aria-label="t('catalogues.title')">
      <button
        v-for="kind in ['species', 'measurement_model', 'tackle_categories'] as const"
        :key="kind"
        class="min-h-11 rounded border border-line px-4"
        :class="section === kind ? 'bg-night text-white' : 'bg-white'"
        :aria-pressed="section === kind"
        :disabled="busy"
        @click="changeSection(kind)"
      >
        {{ t(`catalogues.sections.${kind}`) }}
      </button>
    </nav>
    <details v-if="metadata" class="mb-4 text-sm">
      <summary>{{ t('catalogues.versions') }}</summary>
      <p class="break-all">
        {{ t('catalogues.sourceVersion') }}:
        {{ sourceVersion ?? metadata.source_version ?? t('catalogues.unknown') }}
      </p>
      <p class="break-all">
        {{ t('catalogues.editorialVersion') }}:
        {{ metadata.species_active_version ?? t('catalogues.unknown') }}
      </p>
      <p class="break-all">
        {{ t('catalogues.categoryVersion') }}:
        {{ metadata.categories_active_version ?? t('catalogues.unknown') }}
      </p>
    </details>
    <ErrorBanner :message="error" class="mb-4" />
    <p v-if="success" role="status" class="mb-4 rounded border border-success p-3">{{ success }}</p>
    <p v-if="busy" role="status">{{ t('catalogues.loading') }}</p>
    <button
      type="button"
      class="mb-4 min-h-11 rounded border border-line px-4"
      :disabled="busy"
      @click="reloadCatalogue"
    >
      {{ t('catalogues.reload') }}
    </button>
    <section v-if="section === 'species'" class="space-y-4">
      <form class="flex flex-wrap gap-2" @submit.prevent="search()">
        <input
          v-model="query"
          class="min-h-11 min-w-0 flex-1 rounded border border-line bg-white p-3"
          :aria-label="t('catalogues.search')"
        /><PrimaryButton type="submit" :busy="busy">{{ t('catalogues.search') }}</PrimaryButton>
      </form>
      <p v-if="!species.length && !busy">{{ t('catalogues.empty') }}</p>
      <div class="max-h-96 overflow-y-auto rounded border border-line bg-white">
        <button
          v-for="item in species"
          :key="item.id"
          class="block w-full border-b border-line p-3 text-left"
          :disabled="busy"
          @click="openSpecies(item)"
        >
          <span class="block font-semibold">{{ localName(item) }}</span
          ><span class="block text-sm italic">{{ item.scientific_name }}</span>
        </button>
      </div>
      <button
        v-if="speciesNext"
        class="min-h-11 rounded border border-line px-4"
        :disabled="busy"
        @click="search(true)"
      >
        {{ t('catalogues.more') }}
      </button>
      <template v-if="selectedSpecies"
        ><SpeciesProvenance :species="selectedSpecies" />
        <div class="space-y-2">
          <h3 class="font-semibold">{{ t('catalogues.editorial') }}</h3>
          <p v-for="(names, language) in selectedSpecies.editorial.names" :key="language">
            {{ language.toUpperCase() }}:
            {{
              names === null
                ? t('catalogues.inheritNames')
                : names.join(' / ') || t('catalogues.scientificFallback')
            }}<span class="block whitespace-pre-wrap">{{
              selectedSpecies.editorial.notes[language]
            }}</span>
          </p>
        </div>
        <PrimaryButton v-if="manageable && !editing" :busy="busy" @click="editSpecies">{{
          t('catalogues.newDraft')
        }}</PrimaryButton></template
      >
    </section>
    <section v-else-if="section === 'measurement_model'" class="space-y-4">
      <p>{{ t('catalogues.modelNotice') }}</p>
      <PrimaryButton v-if="manageable && !editing" :busy="busy" @click="newModel">{{
        t('catalogues.newModel')
      }}</PrimaryButton>
      <p v-if="!models.length && !busy">{{ t('catalogues.empty') }}</p>
      <button
        v-for="model in models"
        :key="model.id"
        class="block w-full rounded border border-line bg-white p-3 text-left"
        :disabled="busy"
        @click="openModel(model)"
      >
        <span v-if="model.species_scientific_name" class="block font-semibold italic">{{
          model.species_scientific_name
        }}</span
        ><code class="block break-all text-sm">{{ model.payload.species_id }}</code
        ><code class="break-all"
          >{{ model.normalized.formula }} · a={{ model.normalized.a_kg_m_power }} · b={{
            model.normalized.b
          }}</code
        ></button
      ><button
        v-if="modelsNext"
        class="min-h-11 rounded border border-line px-4"
        :disabled="busy"
        @click="moreModels"
      >
        {{ t('catalogues.more') }}</button
      ><template v-if="selectedModel"
        ><h2 class="font-semibold">{{ t('catalogues.versions') }}</h2>
        <PublishedMeasurementDetails
          v-for="version in versions"
          :key="version.published_version"
          :model="version"
        />
        <button
          v-if="versionsNext"
          class="min-h-11 rounded border border-line px-4"
          :disabled="busy"
          @click="moreVersions"
        >
          {{ t('catalogues.more') }}</button
        ><PrimaryButton v-if="manageable && !editing" :busy="busy" @click="editModel">{{
          t('catalogues.newDraft')
        }}</PrimaryButton></template
      >
    </section>
    <section v-else class="space-y-4">
      <p>{{ t('catalogues.categoriesNotice') }}</p>
      <article
        v-for="category in categories?.categories"
        :key="category.id"
        class="rounded border border-line bg-white p-3"
      >
        <h2 class="font-semibold">{{ category.id }} · {{ category.position }}</h2>
        <p v-for="(label, language) in category.labels" :key="language">
          {{ language.toUpperCase() }} · {{ label }}
        </p>
      </article>
      <details>
        <summary>{{ t('catalogues.commonFields') }}</summary>
        <pre class="overflow-x-auto whitespace-pre-wrap break-words text-sm">{{
          JSON.stringify(categories?.fields, null, 2)
        }}</pre>
      </details>
      <PrimaryButton
        v-if="manageable && categories && !editing"
        :busy="busy"
        @click="editCategories"
        >{{ t('catalogues.newDraft') }}</PrimaryButton
      >
    </section>
    <form
      v-if="editing"
      class="my-6 space-y-4 rounded-xl border border-line bg-white p-4"
      @submit.prevent="save"
    >
      <h2 class="text-xl font-semibold">
        {{ draft ? t(`catalogues.status.${draft.status}`) : t('catalogues.newDraft') }}
      </h2>
      <p v-if="draft">{{ t('catalogues.revision') }} {{ draft.version }}</p>
      <p v-if="dirty" class="text-warning">{{ t('catalogues.unsaved') }}</p>
      <ul v-if="Object.keys(fields).length" class="text-danger">
        <li v-for="(messages, key) in fields" :key="key">{{ key }}: {{ messages.join(' ') }}</li>
      </ul>
      <SpeciesEditorialForm
        v-if="section === 'species'"
        :key="editorKey"
        :initial="typedEditorial"
        :disabled="busy || !manageable || draft?.status === 'published'"
        @change="payload = $event as unknown as Record<string, unknown>"
      />
      <MeasurementModelForm
        v-else-if="section === 'measurement_model' && metadata"
        :key="editorKey"
        :initial="typedModel"
        :species-name="modelSpeciesName"
        :metadata="metadata"
        :disabled="busy || !manageable || draft?.status === 'published'"
        @change="payload = $event as unknown as Record<string, unknown>"
        @choose-species="openPicker"
        @validity="editorValid = $event"
      />
      <CategoriesForm
        v-else-if="section === 'tackle_categories'"
        :key="editorKey"
        :initial="typedCategories"
        :disabled="busy || !manageable || draft?.status === 'published'"
        @change="payload = $event"
      />
      <template v-if="draft?.status !== 'published' && manageable"
        ><FormField
          v-model="reason"
          :label="t('catalogues.reason')"
          minlength="3"
          maxlength="500"
          required
        /><PrimaryButton type="submit" :busy="busy" :disabled="conflict || !editorValid">{{
          t('catalogues.saveDraft')
        }}</PrimaryButton
        ><button
          v-if="draft"
          type="button"
          class="ml-3 min-h-11 rounded border border-line px-4"
          :disabled="busy || dirty || conflict"
          @click="openPublish"
        >
          {{ t('catalogues.publish') }}
        </button></template
      >
      <button
        type="button"
        class="ml-3 min-h-11 rounded border border-line px-4"
        :disabled="busy"
        @click="reloadEditor"
      >
        {{ t('catalogues.reloadEditor') }}</button
      ><button
        type="button"
        class="ml-3 min-h-11 rounded border border-line px-4"
        :disabled="busy"
        @click="resetEditor"
      >
        {{ t('catalogues.discard') }}
      </button>
    </form>
    <CatalogueDraftList
      :drafts="drafts"
      :busy="busy"
      :more="draftNext !== null"
      @select="openDraft"
      @more="moreDrafts"
    />
    <CatalogueDialog
      v-if="publishOpen"
      :label="t('catalogues.publish')"
      :busy="busy"
      @close="publishOpen = false"
    >
      <form
        class="mx-auto mt-10 max-w-xl space-y-4 rounded-xl bg-white p-6"
        @submit.prevent="publish"
      >
        <h2 class="text-xl font-semibold">{{ t('catalogues.publish') }}</h2>
        <ErrorBanner :message="error" />
        <ul v-if="Object.keys(fields).length" class="text-danger">
          <li v-for="(messages, key) in fields" :key="key">{{ key }}: {{ messages.join(' ') }}</li>
        </ul>
        <p>{{ t('catalogues.publishNotice') }}</p>
        <label class="flex gap-3"
          ><input v-model="reviewed" type="checkbox" required />{{
            t('catalogues.reviewed')
          }}</label
        ><FormField
          v-model="publishReason"
          :label="t('catalogues.reason')"
          minlength="3"
          maxlength="500"
          required
        /><PrimaryButton type="submit" :busy="busy" :disabled="!reviewed || conflict">{{
          t('catalogues.publish')
        }}</PrimaryButton
        ><button
          type="button"
          class="ml-3 min-h-11 rounded border border-line px-4"
          :disabled="busy"
          @click="publishOpen = false"
        >
          {{ t('catalogues.cancel') }}
        </button>
      </form>
    </CatalogueDialog>
    <CatalogueDialog
      v-if="pickerOpen"
      :label="t('catalogues.chooseSpecies')"
      :busy="busy"
      @close="pickerOpen = false"
    >
      <section class="mx-auto mt-8 max-w-2xl space-y-4 rounded-xl bg-white p-6">
        <h2 class="text-xl font-semibold">{{ t('catalogues.chooseSpecies') }}</h2>
        <ErrorBanner :message="error" />
        <form class="flex gap-2" @submit.prevent="pickerSearch()">
          <input
            v-model="pickerQuery"
            class="min-h-11 min-w-0 flex-1 rounded border border-line p-3"
            :aria-label="t('catalogues.search')"
          /><PrimaryButton type="submit" :busy="busy">{{ t('catalogues.search') }}</PrimaryButton>
        </form>
        <button
          v-for="item in pickerResults"
          :key="item.id"
          class="block w-full rounded border border-line p-3 text-left"
          :disabled="busy"
          @click="chooseSpecies(item)"
        >
          {{ localName(item) }} · {{ item.scientific_name }}</button
        ><button
          v-if="pickerNext"
          class="min-h-11 rounded border border-line px-4"
          :disabled="busy"
          @click="pickerSearch(true)"
        >
          {{ t('catalogues.more') }}</button
        ><button
          class="min-h-11 rounded border border-line px-4"
          :disabled="busy"
          @click="pickerOpen = false"
        >
          {{ t('catalogues.cancel') }}
        </button>
      </section>
    </CatalogueDialog>
  </template>
  <p v-else>{{ t('errors.forbidden') }}</p>
</template>
