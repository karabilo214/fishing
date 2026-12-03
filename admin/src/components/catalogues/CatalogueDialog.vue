<script setup lang="ts">
import { onMounted, onUnmounted, ref } from 'vue'
const props = defineProps<{ label: string; busy?: boolean }>()
const emit = defineEmits<{ close: [] }>()
const panel = ref<HTMLElement | null>(null)
let previous: HTMLElement | null = null
onMounted(() => {
  previous = document.activeElement instanceof HTMLElement ? document.activeElement : null
  panel.value?.focus()
})
onUnmounted(() => {
  if (previous?.isConnected) previous.focus()
})
function keydown(event: KeyboardEvent): void {
  if (event.key === 'Escape') {
    event.preventDefault()
    if (!props.busy) emit('close')
    return
  }
  if (event.key !== 'Tab' || !panel.value) return
  const controls = Array.from(
    panel.value.querySelectorAll<HTMLElement>(
      'button:not([disabled]),input:not([disabled]),select:not([disabled]),textarea:not([disabled]),a[href],[tabindex="0"]',
    ),
  )
  const first = controls[0],
    last = controls[controls.length - 1]
  if (!first || !last) {
    event.preventDefault()
    panel.value.focus()
    return
  }
  const active = document.activeElement
  if (event.shiftKey && (active === first || active === panel.value)) {
    event.preventDefault()
    last.focus()
  } else if (!event.shiftKey && (active === last || active === panel.value)) {
    event.preventDefault()
    first.focus()
  }
}
</script>
<template>
  <div class="fixed inset-0 z-50 overflow-y-auto bg-night/60 p-4">
    <div
      ref="panel"
      role="dialog"
      aria-modal="true"
      :aria-label="label"
      tabindex="-1"
      class="mx-auto my-6 max-w-3xl rounded-xl bg-white p-4 outline-none"
      @keydown="keydown"
    >
      <slot />
    </div>
  </div>
</template>
