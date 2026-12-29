<!-- One setting as a row: what it is, the control, and why. -->
<template>
  <div class="field">
    <div class="name">{{ label }}</div>
    <div class="control"><slot /></div>
    <div class="note text-medium-emphasis"><slot name="note">{{ note }}</slot></div>
  </div>
</template>

<script setup>
defineProps({ label: String, note: String });
</script>

<style scoped>
.field {
  display: grid;
  grid-template-columns: minmax(0, 12rem) minmax(0, 20rem) minmax(0, 1fr);
  gap: 4px 16px;
  align-items: center;
  padding: 8px 0;
  border-bottom: 1px solid rgba(var(--v-border-color), var(--v-border-opacity));
}
.name { font-weight: 500; overflow-wrap: anywhere; }
.note { font-size: 0.8125rem; }
@media (max-width: 960px) {
  .field { grid-template-columns: minmax(0, 1fr); }
}
</style>
