import { flushPromises, mount, type VueWrapper } from '@vue/test-utils'
import { createPinia, setActivePinia } from 'pinia'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { createI18n } from 'vue-i18n'
import type { RouteLocationNormalized } from 'vue-router'
import {
  cataloguesApi,
  cloneCatalogue,
  emptyMeasurement,
  type CatalogueDraft,
  type CatalogueMetadata,
  type CatalogueSpecies,
  type SpeciesEditorial,
  type TackleCategory,
} from '@/api/catalogues'
import { ApiError, http } from '@/api/http'
import type { Admin, AdminRole } from '@/api/types'
import CategoriesForm from '@/components/catalogues/CategoriesForm.vue'
import CatalogueDialog from '@/components/catalogues/CatalogueDialog.vue'
import MeasurementModelForm from '@/components/catalogues/MeasurementModelForm.vue'
import PublishedMeasurementDetails from '@/components/catalogues/PublishedMeasurementDetails.vue'
import SpeciesEditorialForm from '@/components/catalogues/SpeciesEditorialForm.vue'
import { catalogueSourceUrl } from '@/composables/catalogueFormat'
import en from '@/i18n/en'
import { redirectFor } from '@/router'
import { useAuthStore } from '@/stores/auth'
import CataloguesView from '@/views/CataloguesView.vue'
const sha = 'a'.repeat(64),
  active = 'b'.repeat(64)
const editorial: SpeciesEditorial = {
  names: { en: null, de: null, ru: null, uk: null },
  notes: { en: null, de: null, ru: null, uk: null },
}
const species: CatalogueSpecies = {
  id: '00000000-0000-4000-8000-000000000001',
  scientific_name: 'Esox lucius',
  classification: {
    kingdom: 'Animalia',
    phylum: null,
    class: null,
    order: null,
    family: null,
    genus: 'Esox',
  },
  aliases: [{ language: 'en', name: 'Pike', source_ids: ['col:1'] }],
  source_records: [
    {
      id: 'col:1',
      rights: 'CC BY',
      rights_url: 'https://creativecommons.org/licenses/by/4.0/',
      attribution: 'Synthetic source credits',
      source_locator: 'https://api.checklistbank.org/dataset/1/taxon/1',
      private_bad_url: 'javascript:alert(1)',
    },
  ],
  source_conflicts: [],
  extinction_status: 'unknown',
  extinct: null,
  source_version: sha,
  editorial,
  editorial_version: null,
}
const metadata: CatalogueMetadata = {
  languages: ['en', 'de', 'ru', 'uk'],
  source_version: sha,
  species_active_version: null,
  categories_active_version: null,
  category_ids: ['rods', 'reels', 'lines', 'lures', 'hooks', 'rigs', 'other'],
  length_types: ['TL', 'FL', 'SL'],
  source_length_units: ['cm', 'm'],
  source_mass_units: ['g', 'kg'],
  page_limit: 50,
}
const categories: TackleCategory[] = metadata.category_ids.map((id, index) => ({
  id,
  position: index,
  labels: { en: id, de: id, ru: id, uk: id },
}))
function administrator(role: AdminRole = 'data_manager'): Admin {
  return {
    id: 'admin-1',
    email: 'admin@example.test',
    name: 'Admin',
    roles: [role],
    permissions: ['catalogues.view', 'catalogues.manage'],
    two_factor_enabled: true,
    disabled: false,
    last_login_at: null,
    created_at: '2026-12-03T00:00:00Z',
  }
}
function draft(
  payload: object = editorial,
  kind: CatalogueDraft['kind'] = 'species',
): CatalogueDraft {
  return {
    id: '00000000-0000-4000-8000-000000000002',
    kind,
    scope_id: kind === 'species' ? species.id : null,
    version: 1,
    status: 'draft',
    source_version: sha,
    base_active_version: null,
    payload: cloneCatalogue(payload) as Record<string, unknown>,
    published_version: null,
    created_at: '2026-12-03T00:00:00Z',
    updated_at: '2026-12-03T00:00:00Z',
  }
}
function i18n() {
  return createI18n({ legacy: false, locale: 'en', messages: { en } })
}
function view() {
  return mount(CataloguesView, { global: { plugins: [i18n()] } })
}
function button(wrapper: VueWrapper, text: string) {
  const found = wrapper.findAll('button').find((b) => b.text() === text)
  if (!found) throw new Error(`Missing button: ${text}`)
  return found
}
async function openSpecies(wrapper: VueWrapper) {
  await flushPromises()
  const found = wrapper.findAll('button').find((b) => b.text().includes('Pike'))
  if (!found) throw new Error('Species missing')
  await found.trigger('click')
  await flushPromises()
}
beforeEach(() => {
  vi.restoreAllMocks()
  setActivePinia(createPinia())
  useAuthStore().admin = administrator()
  vi.spyOn(cataloguesApi, 'metadata').mockResolvedValue(metadata)
  vi.spyOn(cataloguesApi, 'species').mockResolvedValue({
    data: [species],
    meta: { source_version: sha, editorial_version: null, next_after: null, limit: 50 },
  })
  vi.spyOn(cataloguesApi, 'speciesDetail').mockResolvedValue(species)
  vi.spyOn(cataloguesApi, 'drafts').mockResolvedValue({
    data: [],
    meta: { next_after: null, limit: 50 },
  })
  vi.spyOn(cataloguesApi, 'categories').mockResolvedValue({ version: null, categories, fields: [] })
  vi.spyOn(cataloguesApi, 'modelVersions').mockResolvedValue({
    data: [],
    meta: { next_after: null, limit: 50 },
  })
  vi.spyOn(cataloguesApi, 'models').mockResolvedValue({
    data: [],
    meta: { next_after: null, limit: 50 },
  })
  vi.spyOn(cataloguesApi, 'createSpeciesDraft').mockImplementation(async (_id, input) =>
    draft(input.payload),
  )
  vi.spyOn(cataloguesApi, 'publish').mockImplementation(async (value) => ({
    ...value,
    status: 'published',
    published_version: active,
    version: value.version + 1,
  }))
  vi.spyOn(cataloguesApi, 'draft').mockImplementation(async () => draft())
})
describe('catalogue roles and source boundary', () => {
  it.each(['support', 'moderator', 'finance', 'technical_administrator'] as const)(
    'denies %s even with forged permissions',
    async (role) => {
      useAuthStore().admin = administrator(role)
      const wrapper = view()
      await flushPromises()
      expect(cataloguesApi.metadata).not.toHaveBeenCalled()
      expect(wrapper.text()).toContain('Not enough permissions')
      expect(
        redirectFor(
          {
            meta: { permission: 'catalogues.view', roles: ['super_admin', 'data_manager'] },
            fullPath: '/catalogues',
          } as unknown as RouteLocationNormalized,
          administrator(role),
        ),
      ).toBe('/')
      wrapper.unmount()
    },
  )
  it.each(['super_admin', 'data_manager'] as const)(
    'allows %s and only explicit bounded searches',
    async (role) => {
      useAuthStore().admin = administrator(role)
      const wrapper = view()
      await flushPromises()
      expect(cataloguesApi.species).toHaveBeenCalledTimes(1)
      await wrapper.get('input[aria-label="Search scientific and local names"]').setValue('Pike')
      expect(cataloguesApi.species).toHaveBeenCalledTimes(1)
      await wrapper.get('form').trigger('submit')
      await flushPromises()
      expect(cataloguesApi.species).toHaveBeenLastCalledWith({
        source_version: sha,
        q: 'Pike',
        after: undefined,
        limit: 50,
      })
      await openSpecies(wrapper)
      expect(wrapper.text()).toContain('Synthetic source credits')
      expect(wrapper.findAll('a').every((a) => a.attributes('href')?.startsWith('https://'))).toBe(
        true,
      )
      wrapper.unmount()
    },
  )
  it('rejects executable, private, credentialed and off-list links', () => {
    for (const value of [
      'javascript:alert(1)',
      'file:///private/data',
      'https://example.test/source',
      'https://user@api.checklistbank.org/data',
      'https://api.checklistbank.org:443/data',
    ])
      expect(catalogueSourceUrl(value)).toBeNull()
    expect(catalogueSourceUrl('https://creativecommons.org/licenses/by/4.0/')).toBeTruthy()
  })
})
describe('editorial workflow', () => {
  it('saves draft then publishes only after separate reason and review', async () => {
    const wrapper = view()
    await openSpecies(wrapper)
    await button(wrapper, 'New draft version').trigger('click')
    await flushPromises()
    await wrapper.getComponent(SpeciesEditorialForm).find('input[type="checkbox"]').setValue(false)
    await wrapper
      .getComponent(SpeciesEditorialForm)
      .find('textarea')
      .setValue('Northern pike\nPike')
    await wrapper.get('input[minlength="3"]').setValue('Editorial review')
    const form = must(wrapper.findAll('form').find((f) => f.text().includes('Save draft')))
    await form.trigger('submit')
    await flushPromises()
    expect(cataloguesApi.createSpeciesDraft).toHaveBeenCalledWith(species.id, {
      source_version: sha,
      base_active_version: null,
      payload: { ...editorial, names: { ...editorial.names, en: ['Northern pike', 'Pike'] } },
      reason: 'Editorial review',
    })
    expect(cataloguesApi.publish).not.toHaveBeenCalled()
    await button(wrapper, 'Publish reviewed version').trigger('click')
    await flushPromises()
    const dialog = wrapper.get('[role="dialog"]')
    expect(dialog.get('input[type="checkbox"]').element).toHaveProperty('checked', false)
    expect(dialog.find('.animate-spin').exists()).toBe(false)
    await dialog.get('input[type="checkbox"]').setValue(true)
    await dialog.get('input[minlength="3"]').setValue('Source reviewed for publication')
    await dialog.get('form').trigger('submit')
    await flushPromises()
    expect(cataloguesApi.publish).toHaveBeenCalledTimes(1)
    expect(cataloguesApi.publish).toHaveBeenCalledWith(
      expect.objectContaining({ version: 1, base_active_version: null }),
      'Source reviewed for publication',
    )
    expect(wrapper.text()).toContain('Publication saved')
    wrapper.unmount()
  })
  it('keeps publication conflicts visible inside the open dialog', async () => {
    vi.mocked(cataloguesApi.drafts).mockResolvedValue({
      data: [draft()],
      meta: { next_after: null, limit: 50 },
    })
    vi.mocked(cataloguesApi.publish).mockRejectedValue(new ApiError(409, 'catalogue_conflict'))
    const wrapper = view()
    await flushPromises()
    await must(wrapper.findAll('button').find((b) => b.text().includes('Revision 1'))).trigger(
      'click',
    )
    await flushPromises()
    await button(wrapper, 'Publish reviewed version').trigger('click')
    await flushPromises()
    const dialog = wrapper.get('[role="dialog"]')
    await dialog.get('input[type="checkbox"]').setValue(true)
    await dialog.get('input[minlength="3"]').setValue('Reviewed current sources')
    await dialog.get('form').trigger('submit')
    await flushPromises()
    expect(dialog.text()).toContain('No retry was sent')
    expect(cataloguesApi.publish).toHaveBeenCalledTimes(1)
    wrapper.unmount()
  })
  it('keeps inherited null distinct from explicit scientific-only empty override', async () => {
    const wrapper = mount(SpeciesEditorialForm, {
      props: { initial: editorial },
      global: { plugins: [i18n()] },
    })
    await wrapper.find('input[type="checkbox"]').setValue(false)
    const value = must(must(wrapper.emitted('change')).slice(-1)[0])[0] as SpeciesEditorial
    expect(value.names.en).toEqual([])
    expect(value.names.ru).toBeNull()
    expect(value.notes.en).toBeNull()
    wrapper.unmount()
  })
  it('preserves form on CAS409 without retry or publication', async () => {
    vi.spyOn(cataloguesApi, 'updateDraft').mockRejectedValue(
      new ApiError(409, 'catalogue_conflict'),
    )
    vi.mocked(cataloguesApi.drafts).mockResolvedValue({
      data: [draft()],
      meta: { next_after: null, limit: 50 },
    })
    const wrapper = view()
    await flushPromises()
    const row = must(wrapper.findAll('button').find((b) => b.text().includes('Revision 1')))
    await row.trigger('click')
    await flushPromises()
    await wrapper.getComponent(SpeciesEditorialForm).find('textarea').setValue('Unpublished note')
    await wrapper.get('input[minlength="3"]').setValue('Manual correction')
    const form = must(wrapper.findAll('form').find((f) => f.text().includes('Save draft')))
    await form.trigger('submit')
    await flushPromises()
    expect(cataloguesApi.updateDraft).toHaveBeenCalledTimes(1)
    expect(cataloguesApi.publish).not.toHaveBeenCalled()
    expect(wrapper.text()).toContain('No retry was sent')
    expect(wrapper.getComponent(SpeciesEditorialForm).find('textarea').element).toHaveProperty(
      'value',
      'Unpublished note',
    )
    wrapper.unmount()
  })
  it('discards late session response and allows a new authorised load', async () => {
    let resolve!: (value: CatalogueMetadata) => void
    vi.mocked(cataloguesApi.metadata).mockImplementationOnce(
      () =>
        new Promise((r) => {
          resolve = r
        }),
    )
    const wrapper = view()
    await flushPromises()
    await wrapper
      .get('input[aria-label="Search scientific and local names"]')
      .setValue('Previous private search')
    useAuthStore().admin = null
    await flushPromises()
    useAuthStore().admin = { ...administrator(), id: 'admin-2' }
    await flushPromises()
    expect(wrapper.text()).toContain('Pike')
    expect(
      wrapper.get('input[aria-label="Search scientific and local names"]').element,
    ).toHaveProperty('value', '')
    resolve({ ...metadata, source_version: 'old-session' })
    await flushPromises()
    expect(wrapper.text()).not.toContain('old-session')
    expect(button(wrapper, 'Reload catalogue data').attributes('disabled')).toBeUndefined()
    wrapper.unmount()
  })
})
describe('model and category editors', () => {
  it('keeps submitted picker query pinned while paging after unsubmitted typing', async () => {
    const wrapper = view()
    await flushPromises()
    await button(wrapper, 'Measurement models').trigger('click')
    await flushPromises()
    await button(wrapper, 'New measurement model draft').trigger('click')
    await flushPromises()
    await button(wrapper, 'Choose species').trigger('click')
    await flushPromises()
    const cursor = '00000000-0000-4000-8000-000000000099'
    vi.mocked(cataloguesApi.species)
      .mockResolvedValueOnce({
        data: [species],
        meta: { source_version: sha, editorial_version: null, next_after: cursor, limit: 50 },
      })
      .mockResolvedValueOnce({
        data: [],
        meta: { source_version: sha, editorial_version: null, next_after: null, limit: 50 },
      })
    const picker = wrapper.get('[role="dialog"]')
    await picker.get('input').setValue('Pike')
    await picker.get('form').trigger('submit')
    await flushPromises()
    await picker.get('input').setValue('Carp')
    await must(picker.findAll('button').find((b) => b.text() === 'Show more')).trigger('click')
    await flushPromises()
    expect(cataloguesApi.species).toHaveBeenLastCalledWith({
      q: 'Pike',
      source_version: sha,
      after: cursor,
      limit: 50,
    })
    wrapper.unmount()
  })
  it('creates model draft from explicit species and source fields without applying it', async () => {
    const create = vi
      .spyOn(cataloguesApi, 'createModelDraft')
      .mockImplementation(async (payload) => ({
        ...draft(payload, 'measurement_model'),
        source_version: null,
        scope_id: '00000000-0000-4000-8000-000000000003',
      }))
    const wrapper = view()
    await flushPromises()
    await button(wrapper, 'Measurement models').trigger('click')
    await flushPromises()
    await button(wrapper, 'New measurement model draft').trigger('click')
    await flushPromises()
    let form = wrapper.getComponent(MeasurementModelForm)
    await must(form.findAll('input[type="text"]')[0]).setValue('0.00001234567890123456789')
    await must(form.findAll('input[type="text"]')[1]).setValue('3.1')
    await button(wrapper, 'Choose species').trigger('click')
    await flushPromises()
    const picker = wrapper.get('[role="dialog"]')
    await picker.get('input').setValue('Pike')
    await picker.get('form').trigger('submit')
    await flushPromises()
    await must(picker.findAll('button').find((b) => b.text() === 'Pike · Esox lucius')).trigger(
      'click',
    )
    await flushPromises()
    form = wrapper.getComponent(MeasurementModelForm)
    expect(form.text()).toContain('Esox lucius')
    expect(must(form.findAll('input[type="text"]')[0]).element).toHaveProperty(
      'value',
      '0.00001234567890123456789',
    )
    await must(form.findAll('input[type="text"]')[2]).setValue('10')
    await must(form.findAll('input[type="text"]')[3]).setValue('80')
    const selects = form.findAll('select')
    await must(selects[0]).setValue('cm')
    await must(selects[1]).setValue('g')
    await must(selects[2]).setValue('TL')
    await form.find('textarea').setValue('Synthetic citation for a UI test only')
    await wrapper.get('input[minlength="3"]').setValue('Synthetic model draft')
    await must(wrapper.findAll('form').find((f) => f.text().includes('Save draft'))).trigger(
      'submit',
    )
    await flushPromises()
    expect(create).toHaveBeenCalledWith(
      expect.objectContaining({
        species_id: species.id,
        a: '0.00001234567890123456789',
        b: '3.1',
        source_length_unit: 'cm',
        source_mass_unit: 'g',
        length_type: 'TL',
        length_min: '10',
        length_max: '80',
        context: emptyMeasurement().context,
      }),
      'Synthetic model draft',
    )
    expect(cataloguesApi.publish).not.toHaveBeenCalled()
    await button(wrapper, 'Publish reviewed version').trigger('click')
    await flushPromises()
    const dialog = wrapper.get('[role="dialog"]')
    await dialog.get('input[type="checkbox"]').setValue(true)
    await dialog.get('input[minlength="3"]').setValue('Synthetic model publication')
    await dialog.get('form').trigger('submit')
    await flushPromises()
    expect(cataloguesApi.publish).toHaveBeenCalledTimes(1)
    wrapper.unmount()
  })
  it('reopens model draft with one pinned scientific name lookup', async () => {
    const value = {
      ...draft({ ...emptyMeasurement(), species_id: species.id }, 'measurement_model'),
      scope_id: '00000000-0000-4000-8000-000000000003',
    }
    vi.mocked(cataloguesApi.drafts).mockImplementation(async (kind) => ({
      data: kind === 'measurement_model' ? [value] : [],
      meta: { next_after: null, limit: 50 },
    }))
    vi.mocked(cataloguesApi.draft).mockResolvedValue(value)
    const wrapper = view()
    await flushPromises()
    await button(wrapper, 'Measurement models').trigger('click')
    await flushPromises()
    await must(wrapper.findAll('button').find((b) => b.text().includes('Revision 1'))).trigger(
      'click',
    )
    await flushPromises()
    expect(wrapper.getComponent(MeasurementModelForm).text()).toContain('Esox lucius')
    expect(cataloguesApi.speciesDetail).toHaveBeenCalledTimes(1)
    expect(cataloguesApi.speciesDetail).toHaveBeenCalledWith(species.id, sha)
    wrapper.unmount()
  })
  it('preserves invalid integer text and blocks saving instead of clearing source context', async () => {
    const value = {
      ...draft(
        {
          ...emptyMeasurement(),
          species_id: species.id,
          context: { ...emptyMeasurement().context, sample_size: 100 },
        },
        'measurement_model',
      ),
      scope_id: '00000000-0000-4000-8000-000000000003',
    }
    vi.mocked(cataloguesApi.drafts).mockImplementation(async (kind) => ({
      data: kind === 'measurement_model' ? [value] : [],
      meta: { next_after: null, limit: 50 },
    }))
    vi.mocked(cataloguesApi.draft).mockResolvedValue(value)
    const update = vi
      .spyOn(cataloguesApi, 'updateDraft')
      .mockImplementation(async (_id, _version, payload) => ({
        ...value,
        payload: cloneCatalogue(payload) as Record<string, unknown>,
        version: 2,
      }))
    const wrapper = view()
    await flushPromises()
    await button(wrapper, 'Measurement models').trigger('click')
    await flushPromises()
    await must(wrapper.findAll('button').find((b) => b.text().includes('Revision 1'))).trigger(
      'click',
    )
    await flushPromises()
    const form = wrapper.getComponent(MeasurementModelForm)
    const input = must(
      form.findAll('label').find((label) => label.text().startsWith('Sample size')),
    ).get('input')
    await input.setValue('1.5')
    await flushPromises()
    expect(input.element).toHaveProperty('value', '1.5')
    expect(form.text()).toContain('Enter a whole number')
    expect(form.props('initial').context.sample_size).toBe(100)
    expect(button(wrapper, 'Save draft').attributes('disabled')).toBeDefined()
    await must(wrapper.findAll('form').find((f) => f.text().includes('Save draft'))).trigger(
      'submit',
    )
    await flushPromises()
    expect(update).not.toHaveBeenCalled()
    await input.setValue('150')
    await wrapper.get('input[minlength="3"]').setValue('Correct source sample count')
    await must(wrapper.findAll('form').find((f) => f.text().includes('Save draft'))).trigger(
      'submit',
    )
    await flushPromises()
    expect(update).toHaveBeenCalledWith(
      value.id,
      1,
      expect.objectContaining({ context: expect.objectContaining({ sample_size: 150 }) }),
      'Correct source sample count',
    )
    wrapper.unmount()
  })
  it('uses the newly published model version as the next explicit revision base', async () => {
    const modelId = '00000000-0000-4000-8000-000000000003',
      oldVersion = 'c'.repeat(64)
    const sourcePayload = {
      ...emptyMeasurement(),
      species_id: species.id,
      a: '0.01',
      b: '3',
      source_length_unit: 'cm' as const,
      source_mass_unit: 'g' as const,
      length_type: 'TL' as const,
      length_min: '10',
      length_max: '80',
      citation: { ...emptyMeasurement().citation, text: 'Synthetic source' },
    }
    const original = {
      id: modelId,
      species_scientific_name: species.scientific_name,
      published_version: oldVersion,
      payload: sourcePayload,
      published_at: '2026-12-03T00:00:00Z',
      automatic_use: false as const,
      normalized: {
        formula: 'mass_kg = a * length_m ** b',
        a_kg_m_power: '10',
        b: '3',
        length_min_m: '0.1',
        length_max_m: '0.8',
        method: 'ieee754-double-source-units-to-si/v1' as const,
        precision: 'derived_double_approximation' as const,
      },
    }
    const latest = { ...original, published_version: active }
    vi.mocked(cataloguesApi.models)
      .mockResolvedValueOnce({ data: [original], meta: { next_after: null, limit: 50 } })
      .mockResolvedValue({ data: [latest], meta: { next_after: null, limit: 50 } })
    vi.spyOn(cataloguesApi, 'modelVersions').mockResolvedValue({
      data: [original, latest],
      meta: { next_after: null, limit: 50 },
    })
    const revise = vi
      .spyOn(cataloguesApi, 'reviseModel')
      .mockImplementation(async (_id, base, payload) => ({
        ...draft(payload, 'measurement_model'),
        scope_id: modelId,
        base_active_version: base,
      }))
    const wrapper = view()
    await flushPromises()
    await button(wrapper, 'Measurement models').trigger('click')
    await flushPromises()
    await must(wrapper.findAll('button').find((b) => b.text().includes('mass_kg'))).trigger('click')
    await flushPromises()
    await button(wrapper, 'New draft version').trigger('click')
    await flushPromises()
    await wrapper.get('input[minlength="3"]').setValue('Synthetic revision')
    await must(wrapper.findAll('form').find((f) => f.text().includes('Save draft'))).trigger(
      'submit',
    )
    await flushPromises()
    await button(wrapper, 'Publish reviewed version').trigger('click')
    await flushPromises()
    const dialog = wrapper.get('[role="dialog"]')
    await dialog.get('input[type="checkbox"]').setValue(true)
    await dialog.get('input[minlength="3"]').setValue('Synthetic publication')
    await dialog.get('form').trigger('submit')
    await flushPromises()
    await button(wrapper, 'Close editor and discard unsaved edits').trigger('click')
    await flushPromises()
    await button(wrapper, 'New draft version').trigger('click')
    await flushPromises()
    await wrapper.get('input[minlength="3"]').setValue('Next synthetic revision')
    await must(wrapper.findAll('form').find((f) => f.text().includes('Save draft'))).trigger(
      'submit',
    )
    await flushPromises()
    expect(revise).toHaveBeenLastCalledWith(
      modelId,
      active,
      sourcePayload,
      'Next synthetic revision',
    )
    wrapper.unmount()
  })
  it('creates category whole-bundle draft preserving stable codes and active CAS', async () => {
    vi.mocked(cataloguesApi.categories).mockResolvedValue({
      version: active,
      categories,
      fields: [],
    })
    const create = vi
      .spyOn(cataloguesApi, 'createCategoriesDraft')
      .mockImplementation(async (_base, payload) => ({
        ...draft(payload, 'tackle_categories'),
        base_active_version: active,
        source_version: null,
      }))
    const wrapper = view()
    await flushPromises()
    await button(wrapper, 'Tackle categories').trigger('click')
    await flushPromises()
    await button(wrapper, 'New draft version').trigger('click')
    await flushPromises()
    await must(wrapper.getComponent(CategoriesForm).findAll('input')[1]).setValue('Synthetic rods')
    await wrapper.get('input[minlength="3"]').setValue('Category content review')
    await must(wrapper.findAll('form').find((f) => f.text().includes('Save draft'))).trigger(
      'submit',
    )
    await flushPromises()
    expect(create).toHaveBeenCalledWith(
      active,
      {
        categories: [
          {
            ...must(categories[0]),
            labels: { ...must(categories[0]).labels, en: 'Synthetic rods' },
          },
          ...categories.slice(1),
        ],
      },
      'Category content review',
    )
    expect(cataloguesApi.publish).not.toHaveBeenCalled()
    wrapper.unmount()
  })
  it('keeps dialog keyboard focus inside and supports escape cancellation', async () => {
    const wrapper = mount(CatalogueDialog, {
      props: { label: 'Review publication' },
      slots: {
        default: '<input aria-label="Reason"/><button>Publish</button><button>Cancel</button>',
      },
      attachTo: document.body,
    })
    const panel = wrapper.get('[role="dialog"]')
    expect(document.activeElement).toBe(panel.element)
    await panel.trigger('keydown', { key: 'Tab' })
    expect(document.activeElement).toBe(wrapper.get('input').element)
    await panel.trigger('keydown', { key: 'Tab', shiftKey: true })
    expect(document.activeElement).toBe(must(wrapper.findAll('button')[1]).element)
    await panel.trigger('keydown', { key: 'Tab' })
    expect(document.activeElement).toBe(wrapper.get('input').element)
    await panel.trigger('keydown', { key: 'Escape' })
    expect(wrapper.emitted('close')).toHaveLength(1)
    await wrapper.setProps({ busy: true })
    await panel.trigger('keydown', { key: 'Escape' })
    expect(wrapper.emitted('close')).toHaveLength(1)
    wrapper.unmount()
  })
  it('separates exact source strings from approximate server normalization', () => {
    const payload = {
      ...emptyMeasurement(),
      a: '0.0100000000000000000001',
      b: '3.1',
      source_length_unit: 'cm' as const,
      source_mass_unit: 'g' as const,
    }
    const wrapper = mount(PublishedMeasurementDetails, {
      props: {
        model: {
          id: species.id,
          species_scientific_name: species.scientific_name,
          published_version: active,
          payload,
          published_at: '2026-12-03T00:00:00Z',
          automatic_use: false,
          normalized: {
            formula: 'mass_kg = a * length_m ** b',
            a_kg_m_power: '15.8489319246111',
            b: '3.1',
            length_min_m: '0.1',
            length_max_m: '0.8',
            method: 'ieee754-double-source-units-to-si/v1',
            precision: 'derived_double_approximation',
          },
        },
      },
      global: { plugins: [i18n()] },
    })
    expect(wrapper.text()).toContain('0.0100000000000000000001')
    expect(wrapper.text()).toContain('Computational unit conversion, not a measurement')
    expect(wrapper.text()).toContain('approximate')
    expect(wrapper.findAll('button')).toHaveLength(0)
    wrapper.unmount()
  })
  it('allows intentional empty integer context without confusing invalid text with null', async () => {
    const wrapper = mount(MeasurementModelForm, {
      props: {
        initial: {
          ...emptyMeasurement(),
          context: { ...emptyMeasurement().context, sample_size: 100 },
        },
        metadata,
      },
      global: { plugins: [i18n()] },
    })
    const input = must(
      wrapper.findAll('label').find((label) => label.text().startsWith('Sample size')),
    ).get('input')
    await input.setValue('invalid')
    expect(wrapper.emitted('change')).toBeUndefined()
    expect(wrapper.emitted('validity')).toEqual([[false]])
    expect(input.element).toHaveProperty(
      'validationMessage',
      'Enter a whole number or leave this field empty.',
    )
    await input.setValue('')
    const emitted = must(must(wrapper.emitted('change'))[0])[0] as ReturnType<
      typeof emptyMeasurement
    >
    expect(emitted.context.sample_size).toBeNull()
    expect(wrapper.emitted('validity')).toEqual([[false], [true]])
    expect(input.element).toHaveProperty('validationMessage', '')
    wrapper.unmount()
  })
  it('preserves decimal source strings and never seeds coefficients or global context', async () => {
    const wrapper = mount(MeasurementModelForm, {
      props: { initial: emptyMeasurement(), metadata },
      global: { plugins: [i18n()] },
    })
    const inputs = wrapper.findAll('input[type="text"]')
    await must(inputs[0]).setValue('1.234567890123456789e-20')
    await must(inputs[1]).setValue('3.0123456789')
    const value = must(must(wrapper.emitted('change')).slice(-1)[0])[0] as ReturnType<
      typeof emptyMeasurement
    >
    expect(value.a).toBe('1.234567890123456789e-20')
    expect(value.b).toBe('3.0123456789')
    expect(value.context.country_code).toBeNull()
    expect(value.context.sample_size).toBeNull()
    expect(value.source_length_unit).toBeNull()
    expect(value.species_id).toBeNull()
    wrapper.unmount()
  })
  it('retains all seven stable IDs and four-language labels', async () => {
    const wrapper = mount(CategoriesForm, {
      props: { initial: categories },
      global: { plugins: [i18n()] },
    })
    await wrapper.find('input[type="number"]').setValue('7')
    const value = must(must(wrapper.emitted('change')).slice(-1)[0])[0] as {
      categories: TackleCategory[]
    }
    expect(value.categories.map((c) => c.id)).toEqual(metadata.category_ids)
    expect(must(value.categories[0]).position).toBe(7)
    expect(Object.keys(must(value.categories[0]).labels)).toEqual(['en', 'de', 'ru', 'uk'])
    expect(wrapper.findAll('button')).toHaveLength(0)
    wrapper.unmount()
  })
  it('sends reviewed CAS publication protocol without body logs', async () => {
    const spy = vi
      .spyOn(http, 'post')
      .mockResolvedValue({ data: { data: { ...draft(), status: 'published' } } })
    vi.mocked(cataloguesApi.publish).mockRestore()
    await cataloguesApi.publish(draft(), 'Reviewed source')
    expect(spy).toHaveBeenCalledWith(
      '/catalogues/drafts/00000000-0000-4000-8000-000000000002/publish',
      { base_version: 1, base_active_version: null, reviewed: true, reason: 'Reviewed source' },
    )
  })
})
function must<T>(value: T | undefined): T {
  if (value === undefined) throw new Error('Required fixture value is missing')
  return value
}
