/** @jest-environment jsdom */

import {
  afterEach,
  beforeEach,
  describe,
  expect,
  jest,
  test,
} from "@jest/globals";
import { fetchDatasetValue, getDataset, getDatasetValue } from "Util/dataset";

jest.unmock("Util/dataset");

describe("dataset", () => {
  let app: HTMLDivElement;

  beforeEach(() => {
    app = document.createElement("div");
    app.id = "app";
    app.dataset.refreshRate = "15";
    app.dataset.empty = "";
    document.body.appendChild(app);
  });

  afterEach(() => {
    document.getElementById("app")?.remove();
  });

  describe("getDataset", () => {
    test("returns the app dataset", () => {
      expect(getDataset()).toMatchObject({
        refreshRate: "15",
        empty: "",
      });
    });
  });

  describe("getDatasetValue", () => {
    test("reads a set value", () => {
      expect(getDatasetValue("refreshRate")).toBe("15");
    });

    test("reads an empty value", () => {
      expect(getDatasetValue("empty")).toBe("");
    });

    test("returns undefined for a missing key", () => {
      expect(getDatasetValue("missing")).toBeUndefined();
    });
  });

  describe("fetchDatasetValue", () => {
    test("reads a value", () => {
      expect(fetchDatasetValue("refreshRate")).toBe("15");
    });

    test("reads an empty value", () => {
      expect(fetchDatasetValue("empty")).toBe("");
    });

    test("throws an error for a missing key", () => {
      expect(() => fetchDatasetValue("missing")).toThrow(
        'key "missing" missing from #app div data attributes',
      );
    });
  });
});

describe("without an app element", () => {
  test("getDataset returns an empty object", () => {
    expect(getDataset()).toEqual({});
  });

  test("getDatasetValue returns undefined", () => {
    expect(getDatasetValue("refreshRate")).toBeUndefined();
  });

  test("fetchDatasetValue throws", () => {
    expect(() => fetchDatasetValue("refreshRate")).toThrow(
      'key "refreshRate" missing from #app div data attributes',
    );
  });
});
