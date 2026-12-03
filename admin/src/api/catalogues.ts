import { http } from './http'

export function cloneCatalogue<T>(value: T): T {
  return JSON.parse(JSON.stringify(value)) as T
}
export type CatalogueKind = 'species' | 'measurement_model' | 'tackle_categories'
export type ContentLanguage = 'en' | 'de' | 'ru' | 'uk'
export const contentLanguages: ContentLanguage[] = ['en', 'de', 'ru', 'uk']
export interface SpeciesEditorial {
  names: Record<ContentLanguage, string[] | null>
  notes: Record<ContentLanguage, string | null>
}
export interface CatalogueMetadata {
  languages: ContentLanguage[]
  source_version: string | null
  species_active_version: string | null
  categories_active_version: string | null
  category_ids: string[]
  length_types: ('TL' | 'FL' | 'SL')[]
  source_length_units: ('cm' | 'm')[]
  source_mass_units: ('g' | 'kg')[]
  page_limit: number
}
export interface TackleCategory {
  id: string
  labels: Record<ContentLanguage, string>
  position: number
}
export interface CategoryCatalogue {
  version: string | null
  categories: TackleCategory[]
  fields: Record<string, unknown>[]
}
export interface CatalogueSpecies {
  id: string
  scientific_name: string
  classification: Record<
    'kingdom' | 'phylum' | 'class' | 'order' | 'family' | 'genus',
    string | null
  >
  aliases: { language: ContentLanguage; name: string; source_ids: string[] }[]
  source_records: Record<string, string | null>[]
  source_conflicts: { kind: string; status: string; source_ids: string[] }[]
  extinction_status: 'unknown' | 'reported_extant'
  extinct: false | null
  source_version: string
  editorial: SpeciesEditorial
  editorial_version: string | null
}
export interface MeasurementPayload {
  species_id: string | null
  a: string | null
  b: string | null
  source_length_unit: 'cm' | 'm' | null
  source_mass_unit: 'g' | 'kg' | null
  length_type: 'TL' | 'FL' | 'SL' | null
  length_min: string | null
  length_max: string | null
  context: {
    country_code: string | null
    region: string | null
    stock_code: string | null
    sex: string | null
    life_stage: string | null
    year_start: number | null
    year_end: number | null
    method: string | null
    sample_size: number | null
  }
  citation: {
    text: string | null
    url: string | null
    reference_id: string | null
    provider: string | null
    snapshot: string | null
    record_id: string | null
    sha256: string | null
    licence: string | null
    attribution: string | null
  }
}
export interface PublishedMeasurement {
  id: string
  species_scientific_name: string | null
  published_version: string
  payload: MeasurementPayload
  normalized: {
    formula: string
    method: 'ieee754-double-source-units-to-si/v1'
    precision: 'derived_double_approximation'
    a_kg_m_power: string
    b: string
    length_min_m: string
    length_max_m: string
  }
  published_at: string
  automatic_use: false
}
export interface MeasurementPage {
  data: PublishedMeasurement[]
  meta: { next_after: string | null; limit: number }
}
export function emptyMeasurement(): MeasurementPayload {
  return {
    species_id: null,
    a: null,
    b: null,
    source_length_unit: null,
    source_mass_unit: null,
    length_type: null,
    length_min: null,
    length_max: null,
    context: {
      country_code: null,
      region: null,
      stock_code: null,
      sex: null,
      life_stage: null,
      year_start: null,
      year_end: null,
      method: null,
      sample_size: null,
    },
    citation: {
      text: null,
      url: null,
      reference_id: null,
      provider: null,
      snapshot: null,
      record_id: null,
      sha256: null,
      licence: null,
      attribution: null,
    },
  }
}
export interface CatalogueDraft {
  id: string
  kind: CatalogueKind
  scope_id: string | null
  version: number
  status: 'draft' | 'published'
  source_version: string | null
  base_active_version: string | null
  payload: Record<string, unknown>
  published_version: string | null
  created_at: string
  updated_at: string
}
export interface DraftPage {
  data: CatalogueDraft[]
  meta: { next_after: string | null; limit: number }
}
export interface SpeciesPage {
  data: CatalogueSpecies[]
  meta: {
    source_version: string
    editorial_version: string | null
    next_after: string | null
    limit: number
  }
}
async function get<T>(path: string, params?: object): Promise<T> {
  const response = await http.get<{ data: T }>(`/catalogues/${path}`, { params })
  return response.data.data
}
async function post<T>(path: string, input: object): Promise<T> {
  const response = await http.post<{ data: T }>(`/catalogues/${path}`, input)
  return response.data.data
}
export const cataloguesApi = {
  metadata: () => get<CatalogueMetadata>('metadata'),
  async models(after?: string): Promise<MeasurementPage> {
    return (
      await http.get<MeasurementPage>('/catalogues/measurement-models', {
        params: { after, limit: 50 },
      })
    ).data
  },
  async modelVersions(id: string, after?: string): Promise<MeasurementPage> {
    return (
      await http.get<MeasurementPage>(
        `/catalogues/measurement-models/${encodeURIComponent(id)}/versions`,
        { params: { after, limit: 50 } },
      )
    ).data
  },
  createModelDraft: (payload: MeasurementPayload, reason: string) =>
    post<CatalogueDraft>('measurement-models/drafts', { payload, reason }),
  reviseModel: (
    id: string,
    base_active_version: string,
    payload: MeasurementPayload,
    reason: string,
  ) =>
    post<CatalogueDraft>(`measurement-models/${encodeURIComponent(id)}/drafts`, {
      base_active_version,
      payload,
      reason,
    }),
  categories: () => get<CategoryCatalogue>('tackle-categories'),
  createCategoriesDraft: (
    base_active_version: string | null,
    payload: { categories: TackleCategory[] },
    reason: string,
  ) => post<CatalogueDraft>('tackle-categories/drafts', { base_active_version, payload, reason }),
  async species(params: {
    source_version?: string
    q?: string
    after?: string
    limit?: number
  }): Promise<SpeciesPage> {
    const response = await http.get<SpeciesPage>('/catalogues/species', { params })
    return response.data
  },
  speciesDetail: (id: string, source_version?: string) =>
    get<CatalogueSpecies>(`species/${encodeURIComponent(id)}`, { source_version }),
  async drafts(kind: CatalogueKind, after?: string): Promise<DraftPage> {
    const response = await http.get<DraftPage>('/catalogues/drafts', {
      params: { kind, after, limit: 50 },
    })
    return response.data
  },
  draft: (id: string) => get<CatalogueDraft>(`drafts/${encodeURIComponent(id)}`),
  createSpeciesDraft: (
    id: string,
    input: {
      source_version: string
      base_active_version: string | null
      payload: SpeciesEditorial
      reason: string
    },
  ) => post<CatalogueDraft>(`species/${encodeURIComponent(id)}/drafts`, input),
  async updateDraft(
    id: string,
    base_version: number,
    payload: object,
    reason: string,
  ): Promise<CatalogueDraft> {
    const response = await http.patch<{ data: CatalogueDraft }>(
      `/catalogues/drafts/${encodeURIComponent(id)}`,
      { base_version, payload, reason },
    )
    return response.data.data
  },
  publish: (draft: CatalogueDraft, reason: string) =>
    post<CatalogueDraft>(`drafts/${encodeURIComponent(draft.id)}/publish`, {
      base_version: draft.version,
      base_active_version: draft.base_active_version,
      reviewed: true,
      reason,
    }),
}
