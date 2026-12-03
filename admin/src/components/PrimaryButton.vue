<script setup lang="ts">
defineProps<{ busy?: boolean; disabled?: boolean; type?: 'button' | 'submit' }>()
</script>

<template>
  <button
    :type="type ?? 'button'"
    :disabled="busy || disabled"
    class="inline-flex min-h-11 items-center justify-center rounded-lg bg-brand px-4 font-semibold text-ink transition hover:brightness-95 disabled:opacity-60"
  >
    <span
      v-if="busy"
      class="mr-2 size-4 animate-spin rounded-full border-2 border-ink border-t-transparent"
    />
    <slot />
  </button>
</template>
