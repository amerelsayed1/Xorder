<script setup>
import { nextTick, ref, shallowRef, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { useImageUpload } from './composables/useImageUpload'
import ImageEditor from './image/ImageEditor.vue'
import { ACCEPT, FORMATS } from './image/source.js'

const props = defineProps({
    modelValue: { type: String, default: '' },
    folder: { type: String, default: 'uploads' },
    label: { type: String, default: '' },
    // Where guests will see it (image/placements.js). Worked out from the folder
    // when left out.
    placement: { type: String, default: '' },
    // Read-only mode (e.g. lapsed subscription): block replace/clear/upload/URL.
    disabled: { type: Boolean, default: false },
})

const emit = defineEmits(['update:modelValue'])
const { t } = useI18n()
const { error, validateImageUrl, clearError } = useImageUpload()

const urlInput = ref('')
const showUrlInput = ref(false)

// The crop dialog is open while this holds a file: { file, start }.
const editing = shallowRef(null)
// The original of the picture just uploaded, so "Edit" starts from it again and
// not from the cut copy. Only while this page is open: we keep no originals.
const original = shallowRef(null)
watch(() => props.modelValue, (url) => {
    if (url !== original.value?.url) original.value = null
})

function onChange(e) {
    const file = e.target.files?.[0]
    e.target.value = '' // let the same file be picked again
    if (!file || props.disabled) return
    clearError()
    editing.value = { file, start: null }
}

function editAgain() {
    editing.value = { file: original.value.file, start: original.value.state }
}

const root = ref(null)
async function closeEditor() {
    editing.value = null
    await nextTick()
    // The control that opened it may be gone (an empty box became a picture):
    // a keyboard stays here instead of falling back to the top of the page.
    if (document.activeElement === document.body) root.value?.querySelector('input, button')?.focus({ preventScroll: true })
}

function onDone(result) {
    closeEditor()
    original.value = result
    emit('update:modelValue', result.url)
}

function addUrl() {
    if (!validateImageUrl(urlInput.value)) return

    emit('update:modelValue', urlInput.value.trim())
    urlInput.value = ''
    showUrlInput.value = false
}

function cancelUrl() {
    urlInput.value = ''
    showUrlInput.value = false
    clearError()
}

function clearImage() {
    emit('update:modelValue', '')
    clearError()
}
</script>

<template>
    <div ref="root">
        <span class="label">{{ label || t('common.image') }}</span>
        <div class="mt-1.5">
            <!-- Filled: preview + actions -->
            <div v-if="modelValue" class="iu-preview">
                <img :src="modelValue" alt="" class="iu-thumb" />
                <div v-if="!disabled" class="iu-preview-actions">
                    <button v-if="original" type="button" class="iu-btn" @click="editAgain">{{ t('image_editor.edit') }}</button>
                    <label class="iu-btn">
                        {{ t('common.replace') }}
                        <input type="file" :accept="ACCEPT" class="iu-file" @change="onChange" />
                    </label>
                    <button type="button" @click="clearImage" class="iu-btn iu-btn-danger">{{ t('common.clear') }}</button>
                </div>
            </div>

            <!-- Empty: solid dropzone + optional URL entry -->
            <template v-else-if="disabled">
                <div class="iu-drop iu-drop--disabled">{{ t('common.image') }}</div>
            </template>
            <template v-else>
                <label class="iu-drop">
                    <span class="iu-icon">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" width="20" height="20">
                            <path d="M12 16V4" /><path d="m7 9 5-5 5 5" /><path d="M5 20h14" />
                        </svg>
                    </span>
                    <span class="iu-drop-text">
                        <strong>{{ t('common.upload') }}</strong>
                        <small dir="ltr">{{ FORMATS }}</small>
                    </span>
                    <input type="file" :accept="ACCEPT" class="iu-file" @change="onChange" />
                </label>

                <button v-if="!showUrlInput" type="button" class="iu-link" @click="showUrlInput = true">
                    {{ t('common.paste_url') }}
                </button>

                <div v-else class="iu-url">
                    <input
                        v-model="urlInput"
                        type="url"
                        placeholder="https://example.com/image.jpg"
                        class="input w-full text-sm"
                        @keyup.enter="addUrl"
                    />
                    <div class="iu-url-actions">
                        <button type="button" @click="addUrl" class="btn btn-accent btn-sm">{{ t('common.save') }}</button>
                        <button type="button" @click="cancelUrl" class="btn btn-ghost btn-sm">{{ t('common.cancel') }}</button>
                    </div>
                </div>
            </template>
        </div>
        <p v-if="error" class="text-xs mt-2" style="color:#c0392b" role="alert">{{ t(`image_editor.errors.${error}`) }}</p>
        <ImageEditor
            v-if="editing" :file="editing.file" :start="editing.start" :placement="placement" :folder="folder"
            @done="onDone" @cancel="closeEditor"
        />
    </div>
</template>

<style scoped>
.iu-drop:focus-within, .iu-btn:focus-within { outline: 2px solid var(--accent); outline-offset: 2px; }
.iu-file { position: absolute; width: 1px; height: 1px; opacity: 0; pointer-events: none; }

/* Empty-state upload tile — solid, theme-aware, no dashed border. */
.iu-drop {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 13px 14px;
    border: 1px solid var(--line);
    border-radius: 12px;
    background: var(--page);
    cursor: pointer;
    transition: border-color .15s, background .15s, box-shadow .15s;
}
.iu-drop:hover {
    border-color: var(--accent);
    background: var(--accent-soft, color-mix(in srgb, var(--accent, #f59e0b) 8%, transparent));
}
.iu-icon {
    flex: none;
    width: 40px;
    height: 40px;
    border-radius: 10px;
    display: flex;
    align-items: center;
    justify-content: center;
    background: var(--accent-soft, color-mix(in srgb, var(--accent, #f59e0b) 14%, transparent));
    color: var(--accent, #f59e0b);
}
.iu-drop-text { display: flex; flex-direction: column; line-height: 1.35; }
.iu-drop-text strong { color: var(--ink); font-size: 14px; font-weight: 600; }
.iu-drop-text small { color: var(--muted); font-size: 12px; }

.iu-link {
    margin-top: 8px;
    display: inline-block;
    font-size: 13px;
    font-weight: 500;
    color: var(--accent, #f59e0b);
    background: none;
    border: 0;
    padding: 2px 0;
    cursor: pointer;
}
.iu-link:hover { text-decoration: underline; }

.iu-url { margin-top: 10px; display: flex; flex-direction: column; gap: 8px; }
.iu-url-actions { display: flex; gap: 8px; }

/* Filled-state preview */
.iu-preview { display: flex; align-items: center; gap: 14px; }
.iu-thumb {
    width: 72px;
    height: 72px;
    border-radius: 12px;
    object-fit: cover;
    border: 1px solid var(--line);
    flex: none;
}
.iu-preview-actions { display: flex; gap: 8px; flex-wrap: wrap; }
.iu-btn {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    font-size: 13px;
    font-weight: 500;
    padding: 7px 13px;
    border-radius: 8px;
    border: 1px solid var(--line);
    background: var(--card);
    color: var(--body);
    cursor: pointer;
    transition: border-color .15s, color .15s, background .15s;
}
.iu-btn:hover { border-color: var(--accent); color: var(--accent); }
.iu-btn-danger:hover { border-color: var(--red, #dc2626); color: var(--red, #dc2626); }
</style>
