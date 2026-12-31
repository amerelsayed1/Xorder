import { ref } from 'vue'
import api, { ensureCsrf } from '@xorder/api-client/api.js'

/** Why an upload failed, as a key of `image_editor.errors`. */
export function uploadErrorCode(err) {
  const status = err?.response?.status
  if (!status) return 'network'
  if (status === 401) return 'signed_out'
  if (status === 403) return 'not_allowed'
  if (status === 413) return 'file_too_big'
  if (status === 422) return 'refused'
  if (status === 429) return 'busy'
  return 'upload_failed'
}

/**
 * Composable for image uploads - single source of truth for all image upload operations
 * Handles CSRF, API calls, error handling, and loading states.
 * `error` holds a key of `image_editor.errors`, never a sentence.
 */
export function useImageUpload() {
  const uploading = ref(false)
  const progress = ref(0)
  const error = ref('')

  /**
   * Upload an image file and return the URL
   * @param {File} file - The image file to upload
   * @param {string} folder - The folder to store the image in (logos, covers, categories, items, uploads)
   * @param {AbortSignal} [signal] - Stops the upload; the promise then rejects
   * @returns {Promise<string>} - The URL of the uploaded image
   */
  async function uploadFile(file, folder = 'uploads', signal) {
    error.value = ''
    progress.value = 0
    uploading.value = true

    try {
      await ensureCsrf()
      const formData = new FormData()
      formData.append('image', file)
      formData.append('folder', folder)

      const { data } = await api.post('api/uploads/image', formData, {
        signal,
        onUploadProgress: (e) => { progress.value = e.total ? Math.round((e.loaded / e.total) * 100) : 0 },
      })
      return data.data.url
    } catch (err) {
      if (!signal?.aborted) error.value = uploadErrorCode(err)
      throw err
    } finally {
      uploading.value = false
    }
  }

  /**
   * Validate an image URL
   * @param {string} url - The URL to validate
   * @returns {boolean} - Whether the URL is valid
   */
  function validateImageUrl(url) {
    if (!url || !url.trim()) {
      error.value = 'url_empty'
      return false
    }

    try {
      new URL(url)
      error.value = ''
      return true
    } catch {
      error.value = 'url_invalid'
      return false
    }
  }

  /**
   * Clear any errors
   */
  function clearError() {
    error.value = ''
  }

  return {
    uploading,
    progress,
    error,
    uploadFile,
    validateImageUrl,
    clearError,
  }
}
