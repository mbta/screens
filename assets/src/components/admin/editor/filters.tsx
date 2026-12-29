import { type ComponentType, useState } from "react";
import { AUTOLESS_ATTRIBUTES, type JSON } from "Util/admin";

/**
 * Specifies a component that allows setting a filter function to be applied to
 * screen configuration values.
 *
 * - `update` is a function that updates the filter function: `undefined` if no
 *   filter should be applied, or a function that accepts a screen config value
 *   and returns a boolean indicating whether to include it in the results
 */
export type Filter = ComponentType<{
  update: (filter: ((value: JSON) => boolean) | undefined) => void;
}>;

const BOOLEAN_FILTERS = {
  none: undefined,
  true: (value: JSON) => !!value,
  false: (value: JSON) => !value,
};

/** Selectable options for text-based filters. */
const TEXT_FILTER_OPERATORS = {
  contains: { label: "contains", icon: "🔍" },
  doesNotContain: { label: "does not contain", icon: "🚫" },
} as const;

type TextFilterOperator = keyof typeof TEXT_FILTER_OPERATORS;

export const BooleanFilter: Filter = ({ update }) => (
  <select onChange={(e) => update(BOOLEAN_FILTERS[e.target.value])}>
    <option value="none"></option>
    <option value="true">true</option>
    <option value="false">false</option>
  </select>
);

export const buildSelectFilter =
  (options: string[]): Filter =>
  ({ update }) => (
    <select
      onChange={(e) =>
        update(e.target.value ? (value) => value === e.target.value : undefined)
      }
    >
      <option></option>
      {options.map((opt) => (
        <option key={opt} value={opt}>
          {opt}
        </option>
      ))}
    </select>
  );

export const JsonFilter: Filter = ({ update }) => {
  const [hasChanged, setHasChanged] = useState(false);
  const [inputValue, setInputValue] = useState("");
  const [operator, setOperator] = useState<TextFilterOperator>("contains");

  // Stringify JSON the same way as `JsonInput` so this filter effectively
  // searches through the visible contents of each input. This makes it more
  // intuitive to search for partial key-value pairs (e.g. `"read_as": "` to
  // search for headers that have a non-null audio override), though also means
  // it's not possible to match on a structure that spans multiple lines in the
  // formatted JSON.
  const doUpdate = (
    valueToFind: string,
    searchOperator: TextFilterOperator,
  ) => {
    update(
      buildTextFilter(valueToFind, searchOperator, (value, inputValue) =>
        (JSON.stringify(value, null, 2) ?? "").includes(inputValue),
      ),
    );
    setHasChanged(false);
  };

  return (
    <form
      className="admin-editor__text-filter-form"
      onSubmit={(e) => {
        doUpdate(inputValue, operator);
        e.preventDefault();
      }}
    >
      <TextFilterOperatorSelect
        value={operator}
        onChange={(nextOperator) => {
          setOperator(nextOperator);
          doUpdate(inputValue, nextOperator);
        }}
      />
      <div className="admin-editor__text-filter-form__search">
        <input
          {...AUTOLESS_ATTRIBUTES}
          className="admin-editor__json-filter"
          name="input"
          onBlur={(e) => doUpdate(e.target.value, operator)}
          onChange={(e) => {
            setInputValue(e.target.value);
            setHasChanged(true);
          }}
          placeholder="Search"
          value={inputValue}
        />
        {hasChanged && (
          <button type="submit">{TEXT_FILTER_OPERATORS[operator].icon}</button>
        )}
      </div>
    </form>
  );
};

export const StringFilter: Filter = ({ update }) => {
  const [inputValue, setInputValue] = useState("");
  const [operator, setOperator] = useState<TextFilterOperator>("contains");

  const doUpdate = (
    valueToFind: string,
    searchOperator: TextFilterOperator,
  ) => {
    const normalizedValueToFind = valueToFind.toLowerCase();

    update(
      buildTextFilter(
        normalizedValueToFind,
        searchOperator,
        (value, normalizedInput) =>
          typeof value === "string" &&
          value.toLowerCase().includes(normalizedInput),
      ),
    );
  };

  return (
    <div className="admin-editor__text-filter-form">
      <TextFilterOperatorSelect
        value={operator}
        onChange={(nextOperator) => {
          setOperator(nextOperator);
          doUpdate(inputValue, nextOperator);
        }}
      />
      <input
        onChange={(e) => {
          setInputValue(e.target.value);
          doUpdate(e.target.value, operator);
        }}
        placeholder="Search"
        value={inputValue}
      />
    </div>
  );
};

const TextFilterOperatorSelect = ({
  onChange,
  value,
}: {
  onChange: (operator: TextFilterOperator) => void;
  value: TextFilterOperator;
}) => (
  <select
    value={value}
    onChange={(e) => onChange(e.target.value as TextFilterOperator)}
  >
    {Object.entries(TEXT_FILTER_OPERATORS).map(
      ([operator, { icon, label }]) => (
        <option key={operator} value={operator}>
          {label} {icon}
        </option>
      ),
    )}
  </select>
);

const buildTextFilter = (
  inputValue: string,
  operator: TextFilterOperator,
  matches: (value: JSON, inputValue: string) => boolean,
) =>
  // Return a filter function if there's an input value. Otherwise, return undefined so nothing is filtered
  inputValue
    ? (value: JSON) =>
        applyTextFilterOperator(matches(value, inputValue), operator)
    : undefined;

const applyTextFilterOperator = (
  containsValue: boolean,
  operator: TextFilterOperator,
) => (operator === "contains" ? containsValue : !containsValue);
