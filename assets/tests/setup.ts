import { afterEach, beforeEach } from "@jest/globals";

// Adds jest-dom matchers (e.g. `toBeInDocument`) to the expect API from @jest/globals.
// This prevents the need to add this import to every test file withing to use said matchers.
import "@testing-library/jest-dom/jest-globals";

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
