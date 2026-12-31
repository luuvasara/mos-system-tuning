<template>
  <div>
    <v-alert v-if="error || lost" type="error" variant="tonal" class="mb-4">{{ error || lost }}</v-alert>

    <v-card v-if="status" class="mb-4">
      <v-card-title class="text-wrap">
        Kernel values
        <Help text="Settings of the Linux kernel (sysctl). Leave as is keeps what MOS has. A value you set applies at once, is read back, and is set again at every start before pools, Docker and virtual machines." />
      </v-card-title>
      <v-card-text>
        <Field v-for="row in list" :key="row.key" :label="row.title">
          <v-text-field :model-value="draft[row.key] ?? row.saved ?? ''" :aria-label="row.key" placeholder="leave as is" persistent-placeholder
            clearable density="compact" hide-details :disabled="saving || (!row.present && !row.saved)" @update:model-value="draft[row.key] = $event ?? ''" />
          <div class="text-caption text-medium-emphasis text-break mt-1">{{ facts(row) }}</div>
          <template #note>
            {{ row.why }}
            <a v-if="row.url" :href="row.url" target="_blank" rel="noopener" style="color: inherit; text-decoration: underline">{{ row.source }}</a>
            <span v-if="row.key === 'vm.swappiness' && !status.swap"> This server has no swap now.</span>
          </template>
        </Field>
        <Field label="Another value" note="Any kernel value by its name, ex. vm.vfs_cache_pressure and 50. Refused if the kernel does not take it.">
          <v-text-field v-model="newKey" :disabled="saving" aria-label="Name of another value" placeholder="name" density="compact" hide-details class="mb-2" />
          <v-text-field v-model="newValue" :disabled="saving" aria-label="Its value" placeholder="value" density="compact" hide-details />
        </Field>
        <div class="d-flex flex-wrap align-center ga-3 mt-3">
          <v-btn color="primary" :loading="saving" :disabled="saving || !(todo.length || again.length)" @click="save">Save and apply</v-btn>
          <v-btn v-if="todo.length" variant="text" :disabled="saving" @click="discard">Discard changes</v-btn>
          <span v-if="todo.length" class="text-medium-emphasis">Changes are not saved yet.</span>
          <span v-else-if="again.length" class="text-medium-emphasis">Not in effect now: {{ again.map((a) => a[1]).join(', ') }}. Save and apply sets it again.</span>
          <span v-else-if="done" role="status">{{ done }}</span>
        </div>
      </v-card-text>
    </v-card>

    <v-card v-if="status" class="mb-4">
      <v-card-title class="text-wrap">
        Kernel modules at start
        <Help text="A module is a part of the kernel loaded on demand. MOS loads what its hardware needs by itself; list here only a module a program asks for that nothing loads, ex. ntsync for Windows game servers in containers." />
      </v-card-title>
      <v-card-text>
        <Field v-for="m in status.modules" :key="m.name" :label="m.name" note="Loaded at every start. Removing it here leaves it loaded until the next restart.">
          <div class="d-flex align-center justify-space-between ga-3">
            <span>{{ m.loaded ? 'loaded' : 'not loaded' }}</span>
            <v-btn v-if="!m.loaded" size="small" variant="tonal" :aria-label="`Load ${m.name} now`" :disabled="saving" @click="act('load', m.name)">Load now</v-btn>
            <v-btn size="small" variant="tonal" :aria-label="`Remove ${m.name} from start`" :disabled="saving" @click="act('forget', m.name)">Remove</v-btn>
          </div>
        </Field>
        <Field label="Add a module" note="Its name, ex. ntsync. It is loaded now; only a module that loads is kept.">
          <v-text-field v-model="module" :disabled="saving" aria-label="Module name" placeholder="name" density="compact" hide-details />
        </Field>
        <v-btn class="mt-3" color="primary" :loading="saving" :disabled="saving || !module.trim()" @click="act('load', module.trim())">Load and keep</v-btn>
      </v-card-text>
    </v-card>

    <p v-if="status" class="text-medium-emphasis text-body-2">
      {{ status.note }} These two are kept in {{ status.file.replace('/boot/', '') }} on the MOS stick. If the server no longer starts
      properly after a change, put the stick into another computer and delete that file.
    </p>
  </div>
</template>

<script setup>
import { computed, onMounted, onUnmounted, reactive, ref } from 'vue';
import { run } from './api.js';
import Field from './Field.vue';
import Help from './Help.vue';
import { KNOWN, changes, facts, rows, unapplied } from './kernel.js';

const status = ref(null);
const draft = reactive({});
const newKey = ref('');
const newValue = ref('');
const module = ref('');
const saving = ref(false);
const error = ref('');
const lost = ref('');
const done = ref('');

const keys = KNOWN.map((k) => k.key);
const list = computed(() => rows(status.value));
const todo = computed(() => {
  const own = newKey.value.trim() && newValue.value.trim() ? [['set', newKey.value.trim(), newValue.value.trim()]] : [];
  return [...changes(list.value, draft), ...own];
});

const again = computed(() => unapplied(list.value, todo.value));
let retry;
let latest = 0; // an older answer that arrives late is dropped
let gone = false; // the page is left: a save still running must not start reading again

// every listed value, also after a change that answers with fewer; a failed reading is tried again
async function load() {
  if (gone) return;
  const mine = ++latest;
  clearTimeout(retry);
  try {
    const s = await run('kernel', 'status', ...keys);
    if (mine !== latest) return;
    status.value = s;
    lost.value = '';
  } catch (e) {
    if (mine !== latest) return;
    lost.value = e.message;
    retry = setTimeout(load, 5000);
  }
}

function discard() {
  Object.keys(draft).forEach((k) => delete draft[k]);
  newKey.value = '';
  newValue.value = '';
}

// one call each; what fails stays typed, with its reason
async function save() {
  saving.value = true;
  done.value = '';
  error.value = '';
  const failed = [];
  const note = [];
  for (const [verb, key, value] of [...again.value, ...todo.value]) {
    try {
      const s = await run('kernel', verb, key, ...(value === undefined ? [] : [value]));
      if (s.note) note.push(s.note);
      delete draft[key];
      if (key === newKey.value.trim()) {
        newKey.value = '';
        newValue.value = '';
      }
    } catch (e) {
      failed.push(e.message);
    }
  }
  await load();
  error.value = failed.join(' ');
  if (!failed.length) done.value = ['Applied, and kept over restarts.', ...note].join(' ');
  saving.value = false;
}

async function act(verb, name) {
  saving.value = true;
  error.value = '';
  try {
    const s = await run('kernel', verb, name);
    if (verb === 'load') module.value = '';
    await load();
    if (status.value) status.value.note = s.note;
  } catch (e) {
    error.value = e.message;
  } finally {
    saving.value = false;
  }
}

onMounted(load);
onUnmounted(() => {
  gone = true;
  latest += 1;
  clearTimeout(retry);
});
</script>

<style scoped>
/* Text in a tinted box: the tint, border and icon carry the colour, the words are read like any other. */
:deep(.v-alert--variant-tonal .v-alert__content) { color: rgb(var(--v-theme-on-surface)); }
</style>
