import { jest } from "@jest/globals";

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
