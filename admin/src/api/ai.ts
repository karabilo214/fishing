import { http } from './http'

export interface AiModelInput {
  key: string
  provider: string
  remote_model: string
  accepts_images: boolean
  max_output_tokens: number
  reason: string
}
export interface AiInstructionInput {
  task_type: string
  version: string
  body: string
  reason: string
}
export interface AiTaskInput {
  task_type: string
  version: string
  model_key: string
  instruction_version: string
  input_contract_version: string
  output_contract_version: string
  max_output_tokens: number
  reason: string
}
export interface AiModel extends Omit<AiModelInput, 'reason'> {
  created_at: string
}
export interface AiInstruction {
  task_type: string
  version: string
  sha256: string
  created_at: string
}
export interface AiInstructionDetail extends AiInstruction {
  body: string
}
export interface AiTaskConfiguration extends Omit<AiTaskInput, 'reason'> {
  created_at: string
}
export interface AiMetadata {
  task_types: string[]
  providers: { id: string; available: boolean }[]
  contracts: { task_type: string; input_versions: string[]; output_versions: string[] }[]
  runtime: {
    generation_activation_editable: false
    evaluations_available: false
    provider_activation_editable: false
  }
}
export interface AiBudgetSettings {
  enabled: boolean
  currency: string | null
  daily: string | null
  monthly: string | null
  disabled_tasks: string[]
  estimates: Record<string, { version: string; ceiling: string }>
}
export interface AiBudget {
  version: number
  source: 'config' | 'database'
  settings: AiBudgetSettings
  status: {
    control: {
      version: number
      stopped: boolean
      reason: string | null
      currency: string | null
      changed_at: string
    }
    configured: boolean
    warnings: string[]
    currency?: string
    daily?: { exposure: string; limit: string; exhausted: boolean }
    monthly?: { exposure: string; limit: string; exhausted: boolean }
    unresolved?: string
  }
}
export interface AiUsage {
  from: string
  until: string
  requests: { task_type: string; state: string; requests: string }[]
  calls: {
    provider: string
    state: string
    calls: string
    unknown_cost_calls: string
    unknown_usage_calls: string
  }[]
  costs: { provider: string; currency: string; reported_amount: string; reported_calls: string }[]
  usage: { provider: string; meter: string; unit: string; quantity: string; calls: string }[]
  calls_by_task_provider: {
    task_type: string
    provider: string
    state: string
    calls: string
    unknown_cost_calls: string
    unknown_usage_calls: string
  }[]
  costs_by_task_provider: {
    task_type: string
    provider: string
    currency: string
    reported_amount: string
    reported_calls: string
  }[]
  usage_by_task_provider: {
    task_type: string
    provider: string
    meter: string
    unit: string
    quantity: string
    calls: string
  }[]
}
async function get<T>(path: string, params?: Record<string, string>): Promise<T> {
  const { data } = await http.get<{ data: T }>(`/ai/${path}`, { params })
  return data.data
}
async function post<T>(path: string, input: object): Promise<T> {
  const { data } = await http.post<{ data: T }>(`/ai/${path}`, input)
  return data.data
}
export const aiApi = {
  metadata: () => get<AiMetadata>('metadata'),
  models: () => get<AiModel[]>('models'),
  instructions: () => get<AiInstruction[]>('instructions'),
  tasks: () => get<AiTaskConfiguration[]>('task-configurations'),
  instruction: (task_type: string, version: string) =>
    get<AiInstructionDetail>('instructions/show', { task_type, version }),
  registerModel: (input: AiModelInput) => post<AiModel>('models', input),
  registerInstruction: (input: AiInstructionInput) =>
    post<AiInstructionDetail>('instructions', input),
  registerTask: (input: AiTaskInput) => post<AiTaskConfiguration>('task-configurations', input),
  budget: () => get<AiBudget>('budget'),
  async updateBudget(
    base_version: number,
    settings: AiBudgetSettings,
    reason: string,
  ): Promise<AiBudget> {
    const { data } = await http.put<{ data: AiBudget }>('/ai/budget', {
      base_version,
      settings,
      reason,
    })
    return data.data
  },
  controlBudget: (base_control_version: number, stopped: boolean, reason: string) =>
    post<AiBudget>('budget/control', { base_control_version, stopped, reason }),
  usage: (from: string, until: string) => get<AiUsage>('usage', { from, until }),
}
