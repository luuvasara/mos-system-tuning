<template>
  <div>
    <v-alert v-if="error || lost" type="error" variant="tonal" class="mb-4">{{ error || lost }}</v-alert>
    <v-alert v-if="status?.later" type="warning" variant="tonal" class="mb-4">
      {{ status.later }} also sets this limit and is read after this plugin's file, so it wins at the next start.
    </v-alert>

    <v-card v-if="status" class="mb-4">
      <v-card-title class="text-wrap">
        Memory for the ZFS cache
        <Help text="ZFS keeps data it has read in memory (the ARC) to answer the next read without the disks. It gives memory back when programs need it, but not always fast enough, ex. for a virtual machine that is starting." />
      </v-card-title>
      <v-card-text v-if="status.zfs !== 'loaded'">
        ZFS is not installed or its driver is not loaded, so there is nothing to set here. The OpenZFS Driver in the MOS hub
        installs it.<template v-if="status.saved"> Your limit of {{ size(status.saved) }} is kept and applies when the driver loads.</template>
      </v-card-text>
      <v-card-text v-else>
        <template v-if="status.zfs === 'loaded'">
          <Field label="ZFS uses now" note="Memory the cache holds at this moment. It grows as you read, up to the limit.">
            {{ size(status.size) }}
          </Field>
          <Field label="Limit now" :note="origin(status)">
            {{ size(status.c_max) }}
          </Field>
          <Field label="Hit rate" note="Share of reads answered from memory, counted since ZFS was loaded (usually since the last start), not only now. High is good; it is low after a start and after copying files nobody reads twice.">
            {{ hitRate(status) }}
          </Field>
        </template>
        <Field label="Memory" note="Available is what programs could get without swapping. The ZFS cache is not counted in it, although ZFS gives much of it back when asked.">
          {{ size(status.total) }} in all, {{ size(status.available) }} available
        </Field>
        <v-alert v-if="shrinking" type="info" variant="tonal" density="compact" class="mt-3">
          ZFS still holds more than the limit. According to the OpenZFS manual it may not shrink until programs ask for memory.
        </v-alert>
      </v-card-text>
    </v-card>

    <v-card v-if="status && (status.zfs === 'loaded' || status.saved)">
      <v-card-text>
        <Field label="Limit" note="Automatic is right for most: ZFS may then use nearly all memory and gives it back under pressure. Set a limit if virtual machines or containers run short.">
          <v-select v-model="mode" :disabled="saving" aria-label="Limit" :items="modes" density="compact" hide-details @update:model-value="edited = true" />
        </Field>
        <template v-if="mode === 'limit'">
          <Field label="At most, GiB" :note="`Between ${lowest(status)} and ${highest(status)} on this machine, ex. 8. Too low and more reads go to the disks: they get slower and spin up more. No data is lost.`">
            <v-text-field v-model="gib" :disabled="saving" aria-label="At most, GiB" type="number" step="0.5" :min="lowest(status)" :max="highest(status)" density="compact" hide-details @update:model-value="edited = true" />
          </Field>
          <Field label="Suggested" :note="suggestion(status)">
            <v-btn v-if="status.suggested" size="small" variant="tonal" :disabled="saving" @click="useSuggested">Use {{ inGib(status.suggested) }} GiB</v-btn>
            <span v-else>none</span>
          </Field>
        </template>
        <Field v-if="foreign(status)" label="Replace it" :note="`${origin(status)} This page changes it only if you tick this.`">
          <v-checkbox v-model="replace" :disabled="saving" aria-label="Replace the limit that was not set on this page" density="compact" hide-details />
        </Field>
        <div class="d-flex flex-wrap align-center ga-3 mt-3">
          <v-btn color="primary" :loading="saving" :disabled="saving || !(edited || unapplied(status)) || !!why || (foreign(status) && !replace)" @click="save">Save and apply</v-btn>
          <v-btn v-if="edited" variant="text" :disabled="saving" @click="discard">Discard changes</v-btn>
          <span v-if="why" class="text-error">{{ why }}</span>
          <span v-else-if="edited" class="text-medium-emphasis">Changes are not saved yet.</span>
          <span v-else-if="unapplied(status)" class="text-medium-emphasis">ZFS does not have the saved limit now. Save and apply sets it again.</span>
          <span v-else-if="done" role="status">{{ done }}</span>
        </div>
      </v-card-text>
    </v-card>
  </div>
</template>

<script setup>
import { computed, onMounted, onUnmounted, ref } from 'vue';
import { run } from './api.js';
import Field from './Field.vue';
import Help from './Help.vue';
import { GIB, foreign, highest, hitRate, inGib, lowest, origin, problem, size, suggestion, toBytes, unapplied } from './view.js';

const modes = [{ title: 'Automatic (ZFS decides)', value: 'auto' }, { title: 'Set a limit', value: 'limit' }];
const status = ref(null);
const mode = ref('auto');
const gib = ref('');
const edited = ref(false);
const replace = ref(false);
const saving = ref(false);
const error = ref(''); // of the last save
const lost = ref(''); // of the last reading
const done = ref('');
let timer;
let latest = 0; // an older answer that arrives late is dropped
let reading = false; // one poll at a time: a slow answer must not be overtaken by the next one, again and again

// untouched, the field shows the saved limit rounded: the exact one is what gets applied and checked
const bytes = () => (edited.value ? toBytes(gib.value) : status.value.saved);
const why = computed(() => {
  const s = status.value;
  if (!s || mode.value !== 'limit' || !(edited.value || unapplied(s))) return '';
  return problem(edited.value ? gib.value : s.saved / GIB, s);
});
const shrinking = computed(() => status.value?.zfs === 'loaded' && status.value.size > status.value.c_max * 1.01);

// The form follows the machine until the person types.
function fill() {
  const s = status.value;
  if (edited.value || !s) return;
  mode.value = s.saved ? 'limit' : 'auto';
  gib.value = String(Math.min(inGib(s.saved || s.suggested || s.min), highest(s)));
}

async function load() {
  const mine = ++latest;
  reading = true;
  try {
    const s = await run('zfs', 'status');
    if (mine !== latest) return;
    status.value = s;
    lost.value = '';
    fill();
  } catch (e) {
    if (mine === latest) lost.value = e.message;
  } finally {
    reading = false;
  }
}

function useSuggested() {
  gib.value = String(inGib(status.value.suggested));
  edited.value = true;
}

function discard() {
  edited.value = false;
  replace.value = false;
  fill();
}

async function save() {
  saving.value = true;
  latest += 1;
  done.value = '';
  error.value = '';
  try {
    const extra = replace.value ? ['replace'] : [];
    const s = mode.value === 'limit' ? await run('zfs', 'set', String(bytes()), ...extra) : await run('zfs', 'auto', ...extra);
    latest += 1;
    status.value = s;
    edited.value = false;
    replace.value = false;
    if (s.zfs !== 'loaded') done.value = s.note || 'Saved.';
    else done.value = `ZFS now has a limit of ${size(s.c_max)}${s.saved ? ', kept over restarts.' : '.'}`;
    fill();
  } catch (e) {
    error.value = e.message;
  } finally {
    saving.value = false;
  }
}

onMounted(() => {
  load();
  timer = setInterval(() => { if (!saving.value && !reading) load(); }, 5000);
});
onUnmounted(() => clearInterval(timer));
</script>

<style scoped>
/* Text in a tinted box: the tint, border and icon carry the colour, the words are read like any other. */
:deep(.v-alert--variant-tonal .v-alert__content) { color: rgb(var(--v-theme-on-surface)); }
</style>
