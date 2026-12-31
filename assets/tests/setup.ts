import { afterEach, beforeEach, jest } from "@jest/globals";

// Adds jest-dom matchers (e.g. `toBeInDocument`) to the expect API from @jest/globals.
// This prevents the need to add this import to every test file withing to use said matchers.
import "@testing-library/jest-dom/jest-globals";

/**
 * A note on global mocks - Too many global mocks can make tests difficult to
 * reason about, as they apply to all files under test. Developers be judicious
 * when adding mocks to this file. Prefer local mocks and/or restructuring
 * React components to accept props that don't require mocking in the first
 * place.
 */

jest.mock("Util/dataset", () => ({
  __esModule: true,
  fetchDatasetValue: () => "10",
  getDataset: () => ({}),
  getDatasetValue: () => undefined,
}));

/**
 * Installs an opt-in font loading mock for tests that render components which
 * wait for fonts before measuring text. jsdom does not provide
 * `document.fonts`, and `jest.mock` cannot replace a browser property, so
 * define it directly and restore its original descriptor after each test.
 */
export const mockDocumentFonts = () => {
  const originalFonts = Object.getOwnPropertyDescriptor(document, "fonts");

  beforeEach(() => {
    Object.defineProperty(document, "fonts", {
      configurable: true,
      writable: true,
      value: { ready: Promise.resolve() },
    });
  });

  afterEach(() => {
    if (originalFonts) {
      Object.defineProperty(document, "fonts", originalFonts);
    } else {
      Reflect.deleteProperty(document, "fonts");
    }
  });
};
