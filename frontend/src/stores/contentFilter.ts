import { defineStore } from 'pinia'
import { ref } from 'vue'
import { publicContentApi } from '@/api/publicContent'
import { findBannedWord } from '@/utils/contentFilter'

// Earlier versions persisted the list here. It stays in memory now so the raw words never sit in a
// browser's storage, where a user inspecting the site could stumble on them.
const LEGACY_BANNED_WORDS_CACHE_KEY = 'dp-banned-words'

function removeLegacyCache() {
  try {
    localStorage.removeItem(LEGACY_BANNED_WORDS_CACHE_KEY)
  } catch {
    // Unavailable storage holds no legacy list to remove.
  }
}

export const useContentFilterStore = defineStore('contentFilter', () => {
  removeLegacyCache()
  const words = ref<string[]>([])
  let inFlight: Promise<void> | null = null

  /**
   * Fetches the list once per page load, so a list update reaches the web without a redeploy. Until the
   * response arrives, or when it fails, the list is empty and blocks nothing. The server remains the final
   * guard for supported shared mutations such as public D-Days and duty types, while client-only paths
   * remain fail-open until this list is available.
   */
  function load(): Promise<void> {
    if (inFlight) return inFlight

    inFlight = publicContentApi
      .getBannedWords()
      .then((content) => {
        words.value = content.words
      })
      .catch(() => {
        // Keep whatever an earlier load already provided.
      })
      .finally(() => {
        inFlight = null
      })

    return inFlight
  }

  function findBlockedWord(values: readonly (string | null | undefined)[]): string | null {
    return findBannedWord(values, words.value)
  }

  function isBlocked(...values: (string | null | undefined)[]): boolean {
    return findBlockedWord(values) !== null
  }

  return { words, load, findBlockedWord, isBlocked }
})
