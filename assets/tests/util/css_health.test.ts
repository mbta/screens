/**
 * @jest-environment jsdom
 */

import { afterEach, describe, expect, test } from "@jest/globals";
import { appCssFailed, collectCssHealth, SENTINEL_ID } from "Util/css_health";

const addAppStyle = (css: string) => {
  const style = document.createElement("style");
  style.setAttribute("data-app-css", "");
  style.textContent = css;
  document.head.appendChild(style);
};

afterEach(() => {
  document.head.innerHTML = "";
  document.body.innerHTML = "";
  delete window.__screensAppCssLoadErrors;
});

describe("collectCssHealth", () => {
  test("reports a healthy stylesheet", () => {
    addAppStyle(
      `.a { color: red; } #${SENTINEL_ID} { display: none !important; }`,
    );

    const health = collectCssHealth();

    expect(health).toMatchObject({
      sheetPresent: true,
      ruleCount: 2,
      sentinelApplied: true,
      loadErrors: [],
    });
    expect(appCssFailed(health)).toBe(false);
    expect(document.getElementById(SENTINEL_ID)).toBeNull();
  });

  test("detects a stylesheet missing the sentinel rule (e.g. truncated)", () => {
    addAppStyle(".a { color: red; }");

    const health = collectCssHealth();

    expect(health.sentinelApplied).toBe(false);
    expect(appCssFailed(health)).toBe(true);
  });

  test("detects a missing stylesheet", () => {
    const health = collectCssHealth();

    expect(health.sheetPresent).toBe(false);
    expect(health.ruleCount).toBeNull();
    expect(appCssFailed(health)).toBe(true);
  });

  test("includes recorded load errors", () => {
    addAppStyle(`#${SENTINEL_ID} { display: none !important; }`);
    window.__screensAppCssLoadErrors = [
      { href: "https://fonts.example/a.css", at: 1 },
    ];

    const health = collectCssHealth();

    expect(health.loadErrors).toHaveLength(1);
    // A failure of some other stylesheet doesn't mean the app CSS failed.
    expect(appCssFailed(health)).toBe(false);
  });
});

describe("appCssFailed", () => {
  test("is true when the app stylesheet itself errored", () => {
    expect(
      appCssFailed({
        appCssHref: "https://screens/css/dup.css",
        loadErrors: [{ href: "https://screens/css/dup.css", at: 1 }],
        sheetPresent: true,
        ruleCount: 10,
        sentinelApplied: true,
      }),
    ).toBe(true);
  });
});
