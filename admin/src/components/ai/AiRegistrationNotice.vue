<script setup lang="ts">
import { useI18n } from 'vue-i18n'
const { t } = useI18n()
</script>

<template>
  <p class="mb-6 rounded-xl border border-line bg-surface p-4 text-sm">
    {{ t('ai.registrationNotice') }}
  </p>
</template>
