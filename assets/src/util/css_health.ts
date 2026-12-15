import getCsrfToken from "Util/csrf";
import { getDataset, getDatasetValue } from "Util/dataset";
import { getPlayerName, isOutfront } from "Util/outfront";
import { report } from "Util/sentry";
import { isRealScreen } from "Util/utils";

// Populated by an inline script + `onerror` attributes in the page `<head>`,
// since stylesheet errors can occur before this bundle has loaded.
interface CssLoadError {
  href: string;
  at: number;
}

declare global {
  interface Window {
    __screensAppCssLoadErrors?: CssLoadError[];
  }
}

// Must match the last rule in each app's stylesheet.
export const SENTINEL_ID = "screens-css-sentinel";

export interface CssHealth {
  appCssHref: string | null;
  loadErrors: CssLoadError[];
  sheetPresent: boolean;
  ruleCount: number | null;
  sentinelApplied: boolean;
}

export const appCssFailed = ({
  appCssHref,
  loadErrors,
  sheetPresent,
  ruleCount,
  sentinelApplied,
}: CssHealth) =>
  !sheetPresent ||
  ruleCount === 0 ||
  !sentinelApplied ||
  loadErrors.some(({ href }) => href === appCssHref);

export const collectCssHealth = (): CssHealth => {
  const element = document.querySelector<HTMLLinkElement | HTMLStyleElement>(
    "[data-app-css]",
  );
  const sheet = element?.sheet ?? null;

  let ruleCount: number | null = null;
  try {
    ruleCount = sheet ? sheet.cssRules.length : null;
  } catch {
    // Accessing rules of a cross-origin stylesheet throws.
  }

  const probe = document.createElement("div");
  probe.id = SENTINEL_ID;
  document.body.appendChild(probe);
  const sentinelApplied = window.getComputedStyle(probe).display === "none";
  document.body.removeChild(probe);

  return {
    appCssHref: element && "href" in element ? element.href : null,
    loadErrors: window.__screensAppCssLoadErrors ?? [],
    sheetPresent: sheet !== null,
    ruleCount,
    sentinelApplied,
  };
};

const isResourceTiming = (
  entry: PerformanceEntry,
): entry is PerformanceResourceTiming => entry.entryType === "resource";

const resourceTiming = (href: string | null) => {
  if (!href || !window.performance?.getEntriesByName) return null;

  const entry = window.performance.getEntriesByName(href, "resource").pop();

  if (!entry || !isResourceTiming(entry)) return null;

  // Size fields may be zero due to caching or cross-origin timing restrictions.
  return {
    startTime: Math.round(entry.startTime),
    duration: Math.round(entry.duration),
    transferSize: entry.transferSize,
    encodedBodySize: entry.encodedBodySize,
    decodedBodySize: entry.decodedBodySize,
  };
};

const BODY_SNIPPET_LENGTH = 200;

// Re-fetch the stylesheet bypassing the cache, to distinguish a server/network
// problem from a bad copy in the browser cache. The content type, body snippet,
// and serving build help identify non-CSS responses (e.g. error or captive
// portal pages) and assets served by a different build than the page.
const refetch = (href: string | null): Promise<Record<string, unknown>> => {
  if (!href || typeof fetch === "undefined") return Promise.resolve({});

  return fetch(href, { cache: "no-store" })
    .then((response) =>
      response.text().then((body) => ({
        refetchStatus: response.status,
        refetchContentType: response.headers.get("content-type"),
        refetchBuildTime: response.headers.get("x-screens-build"),
        refetchBodyLength: body.length,
        refetchBodySnippet: body.slice(0, BODY_SNIPPET_LENGTH),
        refetchSentinelPresent: body.includes(SENTINEL_ID),
      })),
    )
    .catch((error: unknown) => ({ refetchError: String(error) }));
};

const screenId = () =>
  (isOutfront()
    ? getPlayerName()
    : window.location.pathname.match(/\/v2\/screen\/([^/]+)/)?.[1]) ??
  "unknown";

const logViaServer = (message: string, details: Record<string, unknown>) => {
  const apiOrigin = getDatasetValue("apiOrigin") ?? "";

  fetch(`${apiOrigin}/v2/api/logging/log_frontend_error`, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      "x-csrf-token": getCsrfToken(),
    },
    credentials: "include",
    body: JSON.stringify({
      id: screenId(),
      errorMessage: message,
      stacktrace: JSON.stringify(details),
    }),
  }).catch(() => {});
};

const sendReport = (message: string, details: Record<string, unknown>) => {
  if (!isRealScreen()) {
    console.warn(message, details);
  } else if (getDataset().sentry) {
    report("error", message, details);
  } else {
    logViaServer(message, details);
  }
};

const check = (appId: string) => {
  const health = collectCssHealth();
  const appFailed = appCssFailed(health);

  if (!appFailed && health.loadErrors.length === 0) return;

  const message = appFailed
    ? "App stylesheet failed to load or apply"
    : "External stylesheet failed to load";

  refetch(appFailed ? health.appCssHref : null).then(
    ({ refetchBodySnippet, ...refetchDetails }) =>
      sendReport(message, {
        appId,
        pageBuildTime: getDatasetValue("buildTime") ?? null,
        ...health,
        ...refetchDetails,
        timing: resourceTiming(health.appCssHref),
        online: navigator.onLine,
        msSinceNavigation: Math.round(window.performance?.now() ?? -1),
        fontsStatus: document.fonts?.status ?? null,
        userAgent: navigator.userAgent,
        // Last, since server-side logging truncates details to a fixed length.
        refetchBodySnippet,
      }),
  );
};

/**
 * Once the page has loaded, checks whether the app's stylesheet (and any other
 * stylesheets linked in the page `<head>`) loaded and applied, and reports
 * details if not.
 */
const initCssHealthCheck = (appId: string) => {
  const run = () => {
    try {
      check(appId);
    } catch (error) {
      sendReport("CSS health check failed", { appId, error: String(error) });
    }
  };

  if (document.readyState === "complete") {
    run();
  } else {
    window.addEventListener("load", run);
  }
};

export default initCssHealthCheck;
