<!-- The sections. Each reads and saves on its own, so one that fails leaves the others usable. -->
<template>
  <v-container class="pa-0">
    <p class="mb-4 text-medium-emphasis">System settings MOS has no page for, kept over restarts. Each one stays as MOS has it until you set it.</p>
    <ZfsCard class="mb-4" />
    <KernelCards />
  </v-container>
</template>

<script setup>
import KernelCards from './KernelCards.vue';
import ZfsCard from './ZfsCard.vue';
</script>
