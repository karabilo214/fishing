<script setup lang="ts">
defineProps<{ label: string; error?: string }>()
const model = defineModel<string>({ required: true })
defineOptions({ inheritAttrs: false })
</script>

<template>
  <label class="block">
    <span class="mb-1 block text-sm font-medium">{{ label }}</span>
    <input
      v-model="model"
      v-bind="$attrs"
      class="w-full rounded-lg border border-ink/40 bg-white px-3 py-2 outline-none focus:border-brand focus:ring-2 focus:ring-brand/30"
      :aria-invalid="error ? 'true' : 'false'"
    />
    <span v-if="error" class="mt-1 block text-sm text-danger">{{ error }}</span>
  </label>
</template>
