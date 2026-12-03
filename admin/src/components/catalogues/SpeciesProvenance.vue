<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import type { CatalogueSpecies } from '@/api/catalogues'
import { catalogueSourceUrl } from '@/composables/catalogueFormat'
defineProps<{ species: CatalogueSpecies }>()
const { t } = useI18n()
</script>
<template>
  <section class="min-w-0 space-y-4">
    <h2 class="text-xl font-semibold">{{ species.scientific_name }}</h2>
    <p class="text-sm">{{ t('catalogues.immutableNotice') }}</p>
    <dl class="grid grid-cols-1 gap-2 sm:grid-cols-2">
      <div v-for="(value, key) in species.classification" :key="key">
        <dt class="text-sm">{{ key }}</dt>
        <dd>{{ value ?? t('catalogues.unknown') }}</dd>
      </div>
    </dl>
    <div>
      <h3 class="font-semibold">{{ t('catalogues.sourceNames') }}</h3>
      <p v-for="(alias, index) in species.aliases" :key="index" class="break-words">
        {{ alias.language.toUpperCase() }} · {{ alias.name
        }}<span class="block text-xs">{{ alias.source_ids.join(', ') }}</span>
      </p>
    </div>
    <p>{{ t('catalogues.extinctionStatus') }}: {{ species.extinction_status }}</p>
    <p v-if="species.source_conflicts.length" class="rounded border border-warning p-3">
      {{ t('catalogues.sourceConflict') }}
    </p>
    <details>
      <summary class="cursor-pointer font-semibold">{{ t('catalogues.sources') }}</summary>
      <article
        v-for="source in species.source_records"
        :key="source.id ?? ''"
        class="my-3 rounded border border-line bg-white p-3"
      >
        <dl>
          <div v-for="(value, key) in source" :key="key" class="mb-2">
            <dt class="text-xs font-semibold">{{ key }}</dt>
            <dd class="break-words">
              <a
                v-if="catalogueSourceUrl(value)"
                :href="catalogueSourceUrl(value)!"
                target="_blank"
                rel="noopener noreferrer"
                class="text-brand underline"
                >{{ value }}</a
              ><span v-else>{{ value ?? t('catalogues.unknown') }}</span>
            </dd>
          </div>
        </dl>
      </article>
    </details>
  </section>
</template>
