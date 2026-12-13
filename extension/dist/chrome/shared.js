// Chrome / Firefox (WebExtensions MV3) 共通ユーティリティ

export const ext = globalThis.browser ?? globalThis.chrome;

export const DEFAULT_SETTINGS = Object.freeze({
  schemeName: "quickdl",
  // "instant_video" | "instant_audio" | "popup"
  toolbarBehavior: "instant_video"
});

export async function loadSettings() {
  try {
    const stored = await ext.storage.local.get(DEFAULT_SETTINGS);
    return {
      schemeName: sanitizeSchemeName(stored?.schemeName) || DEFAULT_SETTINGS.schemeName,
      toolbarBehavior: stored?.toolbarBehavior || DEFAULT_SETTINGS.toolbarBehavior
    };
  } catch {
    return { ...DEFAULT_SETTINGS };
  }
}

export async function saveSettings(partial) {
  const current = await loadSettings();
  const next = {
    ...current,
    ...partial
  };
  next.schemeName = sanitizeSchemeName(next.schemeName) || DEFAULT_SETTINGS.schemeName;
  await ext.storage.local.set(next);
  return next;
}

export function sanitizeSchemeName(raw) {
  if (typeof raw !== "string") return "";
  return raw.trim().toLowerCase().replace(/[^a-z0-9+.-]/g, "");
}

export function isDownloadableHttpUrl(rawUrl) {
  if (typeof rawUrl !== "string") return false;
  const trimmed = rawUrl.trim();
  if (!trimmed) return false;
  try {
    const parsed = new URL(trimmed);
    return (
      (parsed.protocol === "http:" || parsed.protocol === "https:") &&
      Boolean(parsed.hostname) &&
      parsed.hostname.includes(".")
    );
  } catch {
    return false;
  }
}

/**
 * Mac アプリ側の URLSchemeRouter と完全互換のカスタムスキーム URL を構築する
 * 例: quickdl://download?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3D...
 */
export function buildQuickDLSchemeUrl({
  targetUrl,
  schemeName = DEFAULT_SETTINGS.schemeName,
  mode = "video",
  playlistSelect = false
}) {
  const cleanTarget = (targetUrl ?? "").trim();
  if (!isDownloadableHttpUrl(cleanTarget)) {
    return null;
  }

  const scheme = sanitizeSchemeName(schemeName) || DEFAULT_SETTINGS.schemeName;
  const encodedUrl = encodeURIComponent(cleanTarget);

  if (playlistSelect) {
    return `${scheme}://playlist?url=${encodedUrl}`;
  }

  if (mode === "audio") {
    return `${scheme}://download?url=${encodedUrl}&mode=audio`;
  }

  return `${scheme}://download?url=${encodedUrl}`;
}
