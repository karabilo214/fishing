<script setup lang="ts">
import { useI18n } from 'vue-i18n'

import { useAuthStore } from '@/stores/auth'

const { t } = useI18n()
const auth = useAuthStore()
</script>

<template>
  <h1 class="text-2xl font-bold">{{ t('dashboard.welcome', { name: auth.admin?.name ?? '' }) }}</h1>
  <p class="mt-2">{{ t('dashboard.hint') }}</p>
</template>
