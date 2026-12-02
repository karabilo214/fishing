import { flushPromises, mount } from '@vue/test-utils'
import { createPinia, setActivePinia } from 'pinia'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { createI18n } from 'vue-i18n'
import type { RouteLocationNormalized } from 'vue-router'

import { aiApi, type AiBudget, type AiMetadata, type AiModelInput } from '@/api/ai'
import { ApiError } from '@/api/http'
import type { Admin } from '@/api/types'
import AiBudgetPanel from '@/components/ai/AiBudgetPanel.vue'
import AiModelForm from '@/components/ai/AiModelForm.vue'
import AiTaskForm from '@/components/ai/AiTaskForm.vue'
import AiUsagePanel from '@/components/ai/AiUsagePanel.vue'
import { formatAiDecimal } from '@/composables/aiFormat'
import en from '@/i18n/en'
import { redirectFor } from '@/router'
import { useAuthStore } from '@/stores/auth'
import AiView from '@/views/AiView.vue'

function must<T>(value: T | undefined): T {
  if (value === undefined) throw new Error('Required test value is missing')
  return value
}

const admin: Admin = {
  id: '1',
  email: 'admin@example.test',
  name: 'Admin',
  roles: ['super_admin'],
  permissions: ['ai.view', 'ai.manage', 'ai.budget.manage', 'ai.usage.view'],
  two_factor_enabled: true,
  disabled: false,
  last_login_at: null,
  created_at: '2026-12-02T00:00:00Z',
}
const metadata: AiMetadata = {
  task_types: ['DAILY_RECOMMENDATION'],
  providers: [{ id: 'openai', available: true }],
  contracts: [
    {
      task_type: 'DAILY_RECOMMENDATION',
      input_versions: ['ai-input/v1'],
      output_versions: ['ai-output/v2'],
    },
  ],
  runtime: {
    generation_activation_editable: false,
    evaluations_available: false,
    provider_activation_editable: false,
  },
}
function budget(version = 1, daily = '1.000000000000000000000001'): AiBudget {
  return {
    version,
    source: 'database',
    settings: {
      enabled: false,
      currency: 'USD',
      daily,
      monthly: '20',
      disabled_tasks: [],
      estimates: {},
    },
    status: {
      control: {
        version: 4,
        stopped: true,
        reason: 'Operator stopped',
        currency: null,
        changed_at: '2026-12-02T00:00:00Z',
      },
      configured: false,
      warnings: ['budget_not_configured'],
    },
  }
}
function i18n() {
  return createI18n({ legacy: false, locale: 'en', messages: { en } })
}
function mockReads() {
  vi.spyOn(aiApi, 'metadata').mockResolvedValue(metadata)
  vi.spyOn(aiApi, 'models').mockResolvedValue([])
  vi.spyOn(aiApi, 'instructions').mockResolvedValue([])
  vi.spyOn(aiApi, 'tasks').mockResolvedValue([])
  vi.spyOn(aiApi, 'budget').mockResolvedValue(budget())
}

beforeEach(() => {
  vi.restoreAllMocks()
  setActivePinia(createPinia())
})

describe('AI administration', () => {
  it('restricts every new route to Super Admin, including Finance', () => {
    const route = {
      name: 'ai',
      fullPath: '/ai',
      meta: { superAdmin: true },
    } as RouteLocationNormalized
    expect(redirectFor(route, admin)).toBeNull()
    for (const role of [
      'support',
      'moderator',
      'data_manager',
      'finance',
      'technical_administrator',
    ] as const)
      expect(redirectFor(route, { ...admin, roles: [role] })).toBe('/')
  })
  it('does not round 24-digit money, quantities or large counts', () => {
    expect(formatAiDecimal('123456789012345678901234.000000000000000000000001', 'en')).toBe(
      '123,456,789,012,345,678,901,234.000000000000000000000001',
    )
    expect(formatAiDecimal('0.000000000000000000000001', 'ru')).toBe('0,000000000000000000000001')
    expect(formatAiDecimal('9007199254740993', 'en')).toBe('9,007,199,254,740,993')
  })
  it('never loads AI data for a non-Super-Admin component mount', async () => {
    const spy = vi.spyOn(aiApi, 'metadata')
    useAuthStore().admin = { ...admin, roles: ['finance'] }
    const wrapper = mount(AiView, { global: { plugins: [i18n()] } })
    await flushPromises()
    expect(spy).not.toHaveBeenCalled()
    expect(wrapper.text()).toContain('Not enough permissions')
    wrapper.unmount()
  })
  it('registers exact model metadata without activating or running a model', async () => {
    mockReads()
    useAuthStore().admin = admin
    const input: AiModelInput = {
      key: 'model-v1',
      provider: 'openai',
      remote_model: 'operator-selected-snapshot',
      accepts_images: false,
      max_output_tokens: 1000,
      reason: 'Register candidate only',
    }
    const register = vi
      .spyOn(aiApi, 'registerModel')
      .mockResolvedValue({ ...input, created_at: '2026-12-02T00:00:00Z' })
    const control = vi.spyOn(aiApi, 'controlBudget')
    const wrapper = mount(AiView, { global: { plugins: [i18n()] } })
    await flushPromises()
    wrapper.findComponent(AiModelForm).vm.$emit('submit', input)
    await flushPromises()
    expect(register).toHaveBeenCalledExactlyOnceWith(input)
    expect(control).not.toHaveBeenCalled()
    expect(wrapper.text()).toContain('does not activate generation')
    expect(wrapper.text()).toContain('model-v1')
    wrapper.unmount()
  })
  it('does not rehydrate data or remain busy after an in-flight session change', async () => {
    mockReads()
    const auth = useAuthStore()
    auth.admin = admin
    let release!: (value: AiMetadata) => void
    vi.mocked(aiApi.metadata).mockImplementationOnce(
      () =>
        new Promise((resolve) => {
          release = resolve
        }),
    )
    const wrapper = mount(AiView, { global: { plugins: [i18n()] } })
    await flushPromises()
    auth.admin = null
    await flushPromises()
    auth.admin = { ...admin, id: '2' }
    await flushPromises()
    release({ ...metadata, task_types: ['OLD_PRIVATE_TASK'] })
    await flushPromises()
    expect(wrapper.text()).not.toContain('OLD_PRIVATE_TASK')
    expect(wrapper.text()).not.toContain('Loading…')
    expect(aiApi.metadata).toHaveBeenCalledTimes(2)
    wrapper.unmount()
  })
  it('keeps a pristine budget editor in sync but preserves dirty input and its base version', async () => {
    const wrapper = mount(AiBudgetPanel, {
      props: { budget: budget(), taskTypes: [], modelKeys: [] },
      global: { plugins: [i18n()] },
    })
    await wrapper.setProps({ budget: budget(2, '2.000000000000000000000002') })
    const daily = must(wrapper.findAll('input[inputmode="decimal"]')[0])
    expect((daily.element as HTMLInputElement).value).toBe('2.000000000000000000000002')
    await daily.setValue('9.000000000000000000000009')
    await wrapper.setProps({ budget: budget(3, '3') })
    expect((daily.element as HTMLInputElement).value).toBe('9.000000000000000000000009')
    await must(wrapper.findAll('form')[1]).trigger('submit')
    const emitted = must(must(wrapper.emitted('save'))[0])
    expect(emitted[0]).toBe(2)
    expect((emitted[1] as AiBudget['settings']).daily).toBe('9.000000000000000000000009')
    wrapper.unmount()
  })
  it('sends control CAS and never retries a stale resume automatically', async () => {
    vi.spyOn(window, 'confirm').mockReturnValue(true)
    mockReads()
    useAuthStore().admin = admin
    const control = vi
      .spyOn(aiApi, 'controlBudget')
      .mockRejectedValue(new ApiError(409, 'ai_budget_control_conflict'))
    const wrapper = mount(AiView, { global: { plugins: [i18n()] } })
    await flushPromises()
    wrapper.findComponent(AiBudgetPanel).vm.$emit('control', 4, false, 'Review complete')
    await flushPromises()
    expect(control).toHaveBeenCalledExactlyOnceWith(4, false, 'Review complete')
    expect(wrapper.text()).toContain('Version conflict')
    wrapper.unmount()
  })
  it('shows exact instruction text as inert text with the server hash', async () => {
    mockReads()
    useAuthStore().admin = admin
    const row = {
      task_type: 'DAILY_RECOMMENDATION',
      version: 'candidate/v1',
      sha256: 'server-sha',
      created_at: '2026-12-02T00:00:00Z',
    }
    vi.mocked(aiApi.instructions).mockResolvedValue([row])
    const text = '  Keep exact spacing\n<img src=x onerror="alert(1)">\n'
    const show = vi.spyOn(aiApi, 'instruction').mockResolvedValue({ ...row, body: text })
    const wrapper = mount(AiView, { global: { plugins: [i18n()] } })
    await flushPromises()
    await must(
      wrapper.findAll('button').find((button) => button.text() === 'Read exact text'),
    ).trigger('click')
    await flushPromises()
    expect(show).toHaveBeenCalledExactlyOnceWith('DAILY_RECOMMENDATION', 'candidate/v1')
    expect(wrapper.find('pre').element.textContent).toBe(text)
    expect(wrapper.find('img').exists()).toBe(false)
    expect(wrapper.text()).toContain('server-sha')
    wrapper.unmount()
  })

  it('requires explicit task choices and clears instruction/contracts when task changes', async () => {
    const wrapper = mount(AiTaskForm, {
      props: {
        taskTypes: ['A', 'B'],
        modelKeys: ['candidate'],
        instructions: [
          { task_type: 'A', version: 'a-v1' },
          { task_type: 'B', version: 'b-v1' },
        ],
        contracts: [
          { task_type: 'A', input_versions: ['a-in'], output_versions: ['a-out'] },
          { task_type: 'B', input_versions: ['b-in'], output_versions: ['b-out'] },
        ],
      },
      global: { plugins: [i18n()] },
    })
    const selects = wrapper.findAll('select')
    expect(selects.map((select) => (select.element as HTMLSelectElement).value)).toEqual([
      '',
      '',
      '',
      '',
      '',
    ])
    await must(selects[0]).setValue('A')
    await must(selects[2]).setValue('a-v1')
    await must(selects[3]).setValue('a-in')
    await must(selects[4]).setValue('a-out')
    expect(wrapper.html()).not.toContain('b-v1')
    await must(selects[0]).setValue('B')
    expect((must(selects[2]).element as HTMLSelectElement).value).toBe('')
    expect((must(selects[3]).element as HTMLSelectElement).value).toBe('')
    expect((must(selects[4]).element as HTMLSelectElement).value).toBe('')
    expect(wrapper.html()).toContain('b-v1')
    wrapper.unmount()
  })

  it('reports currencies and usage meters separately without inventing unknown cost', async () => {
    const usage = {
      from: '2026-12-01',
      until: '2026-12-02',
      requests: [],
      calls: [],
      costs: [],
      usage: [],
      calls_by_task_provider: [
        {
          task_type: 'A',
          provider: 'p',
          state: 'unknown',
          calls: '2',
          unknown_cost_calls: '2',
          unknown_usage_calls: '1',
        },
      ],
      costs_by_task_provider: [
        {
          task_type: 'A',
          provider: 'p',
          currency: 'USD',
          reported_amount: '0.000000000000000000000001',
          reported_calls: '1',
        },
        {
          task_type: 'A',
          provider: 'p',
          currency: 'EUR',
          reported_amount: '2',
          reported_calls: '1',
        },
      ],
      usage_by_task_provider: [
        {
          task_type: 'A',
          provider: 'p',
          meter: 'output_tokens',
          unit: 'token',
          quantity: '9007199254740993',
          calls: '1',
        },
      ],
    }
    const wrapper = mount(AiUsagePanel, { props: { usage }, global: { plugins: [i18n()] } })
    expect(wrapper.text()).toContain('USD')
    expect(wrapper.text()).toContain('EUR')
    expect(wrapper.text()).toContain('0.000000000000000000000001')
    expect(wrapper.text()).toContain('9,007,199,254,740,993')
    expect(wrapper.text()).toContain('Calls with unknown cost')
    expect(wrapper.text()).not.toContain('Total cost')
    const dates = wrapper.findAll('input[type="date"]')
    await must(dates[0]).setValue('2026-12-01')
    await must(dates[1]).setValue('2026-12-02')
    await wrapper.find('form').trigger('submit')
    expect(must(must(wrapper.emitted('load'))[0])).toEqual(['2026-12-01', '2026-12-02'])
    wrapper.unmount()
  })
  it('labels an empty selected report period without inventing a zero cost', () => {
    const usage = {
      from: '2026-12-01',
      until: '2026-12-02',
      requests: [],
      calls: [],
      costs: [],
      usage: [],
      calls_by_task_provider: [],
      costs_by_task_provider: [],
      usage_by_task_provider: [],
    }
    const wrapper = mount(AiUsagePanel, { props: { usage }, global: { plugins: [i18n()] } })
    expect(wrapper.text()).toContain('No AI activity recorded for this period')
    expect(wrapper.text()).not.toContain('Total cost: 0')
    wrapper.unmount()
  })

  it('does not label unknown-cost provider activity as an empty period', () => {
    const usage = {
      from: '2026-12-01',
      until: '2026-12-02',
      requests: [],
      calls: [
        {
          provider: 'p',
          state: 'unknown',
          calls: '1',
          unknown_cost_calls: '1',
          unknown_usage_calls: '1',
        },
      ],
      costs: [],
      usage: [],
      calls_by_task_provider: [],
      costs_by_task_provider: [],
      usage_by_task_provider: [],
    }
    const wrapper = mount(AiUsagePanel, { props: { usage }, global: { plugins: [i18n()] } })
    expect(wrapper.text()).not.toContain('No AI activity recorded for this period')
    wrapper.unmount()
  })
})
