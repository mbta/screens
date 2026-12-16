import cx from "classnames";
import _ from "lodash";
import weakKey from "weak-key";

import { classWithModifier, classWithModifiers, imagePath } from "Util/utils";

const textPills = [
  "red",
  "blue",
  "orange",
  "green",
  "silver",
  "green_b",
  "green_c",
  "green_d",
  "green_e",
  "mattapan",
];
const iconPills = ["cr", "bus", "ferry", "capeflyer"];

const iconPaths: { [key: string]: string } = _.mapValues(
  {
    warning: "alert.svg",
    warning_negative: "alert-black.svg",
    x: "no-service-white.svg",
    shuttle: "bus-white.svg",
    subway: "subway-white.svg",
    "subway-negative-black": "subway-negative-black.svg",
    cr: "commuter-rail.svg",
    capeflyer: "commuter-rail.svg",
    walk: "nearby-white.svg",
    green_b: "gl-b-color.svg",
    green_c: "gl-c-color.svg",
    green_d: "gl-d-color.svg",
    green_e: "gl-e-color.svg",
    bus: "bus-black.svg",
    delay: "clock.svg",
    delay_negative: "clock-negative.svg",
    ferry: "ferry.svg",
    info: "info.svg",
    check_negative: "check_negative.svg",
  },
  imagePath,
);

const srcForIcon = (icon: string) => {
  return iconPaths[icon];
};

const getKey = (elt: string | FreeTextElementType) => {
  if (typeof elt === "string") {
    return elt;
  } else if (elt.format !== undefined) {
    return `${elt.format}--${elt.text}`;
  } else if (elt.route !== undefined) {
    return `route-pill--${elt.route}`;
  } else if (elt.text !== undefined) {
    return `${elt.color}--${elt.text}`;
  } else if (elt.special !== undefined) {
    return `special--${elt.special}`;
  } else if (elt.icon !== undefined) {
    return `icon--${elt.icon}`;
  } else {
    throw new Error("empty free text element");
  }
};

type FreeTextIcon = string | number | { color: string; text: string };

const Icon = ({ icon }: { icon?: FreeTextIcon }) => {
  let iconElt;

  if (!icon) {
    iconElt = null;
  } else if (typeof icon === "object" || typeof icon === "number") {
    iconElt = <TextRoutePill route={icon} />;
  } else if (textPills.includes(icon)) {
    iconElt = <TextRoutePill route={icon} />;
  } else if (iconPills.includes(icon)) {
    iconElt = <IconRoutePill route={icon} />;
  } else {
    iconElt = <img className="free-text__icon-image" src={srcForIcon(icon)} />;
  }

  return <div className="free-text__icon-container">{iconElt}</div>;
};

const InlineIcon = ({ icon }: { icon: string }) => {
  return (
    <span className="free-text__element free-text__inline-icon">
      <img className="free-text__inline-icon-image" src={srcForIcon(icon)} />
    </span>
  );
};

const FormatString = ({
  format,
  text,
}: {
  format: string | null;
  text?: string;
}) => {
  const modifiers = format === null ? [] : [format];
  const className = `free-text__element ${classWithModifiers(
    "free-text__string",
    modifiers,
  )}`;

  return <span className={className}>{text}</span>;
};

const TextRoutePill = ({ route }: { route: FreeTextIcon }) => {
  let routeName: string | number;
  let routeColor: string;
  let branch: string;

  if (typeof route === "object") {
    branch = "";
    routeName = route.text;
    routeColor = route.color;
  } else if (typeof route === "number") {
    branch = "";
    routeName = route;
    routeColor = "yellow";
  } else {
    branch = route.startsWith("green_") ? "branch" : "trunk";
    routeName =
      {
        red: "RL",
        blue: "BL",
        orange: "OL",
        green: "GL",
        silver: "SL",
        green_b: "GL·B",
        green_c: "GL·C",
        green_d: "GL·D",
        green_e: "GL·E",
        mattapan: "M",
      }[route] ?? route;
    routeColor = branch === "branch" ? "green" : route;
  }

  return (
    <span className="free-text__element">
      <div className={classWithModifier("free-text__route-pill", routeColor)}>
        <div
          className={classWithModifier("free-text__route-pill__text", branch)}
        >
          {routeName}
        </div>
      </div>
    </span>
  );
};

const BranchRoutePill = ({
  branches,
  color,
  text,
}: {
  branches: string[];
  color?: string;
  text?: string;
}) => {
  return (
    <span className="free-text__element">
      <span className="free-text__branch-route-pill">
        <span
          className={classWithModifier(
            "free-text__branch-route-pill__main-line",
            color,
          )}
        >
          {text}
        </span>
        {branches?.map((branch) => (
          <span
            className={classWithModifier(
              "free-text__branch-route-pill__branch",
              color,
            )}
            key={branch}
          >
            {branch.toUpperCase()}
          </span>
        ))}
      </span>
    </span>
  );
};

const IconRoutePill = ({ route }: { route: string }) => {
  return (
    <span className="free-text__element">
      <div className={classWithModifier("free-text__route-pill", route)}>
        <img className="free-text__icon-image" src={srcForIcon(route)} />
      </div>
    </span>
  );
};

const TextPill = ({ color, text }: { color: string; text?: string }) => {
  return (
    <span className="free-text__element">
      <div className={classWithModifier("free-text__text-pill", color)}>
        <div className="free-text__text-pill__text">{text}</div>
      </div>
    </span>
  );
};

const Special = ({ data }: { data: string }) => {
  if (data === "break") {
    return <br />;
  }

  return null;
};

interface FreeTextElementType {
  text?: string;
  format?: string;
  route?: string;
  color?: string;
  special?: string;
  icon?: string;
  branches?: string[];
}

const FreeTextElement = ({ elt }: { elt: string | FreeTextElementType }) => {
  if (typeof elt === "string") {
    return <FormatString text={elt} format={null} />;
  } else if (elt.format !== undefined) {
    return <FormatString text={elt.text} format={elt.format} />;
  } else if (elt.branches !== undefined) {
    return (
      <BranchRoutePill
        color={elt.color}
        branches={elt.branches}
        text={elt.text}
      />
    );
  } else if (elt.route !== undefined) {
    return <TextRoutePill route={elt.route} />;
  } else if (elt.color !== undefined) {
    return <TextPill color={elt.color} text={elt.text} />;
  } else if (elt.special !== undefined) {
    return <Special data={elt.special} />;
  } else if (elt.icon !== undefined) {
    return <InlineIcon icon={elt.icon} />;
  }

  return null;
};

const FreeTextLine = ({
  icon,
  text,
}: {
  icon?: string;
  text: (string | FreeTextElementType)[];
}) => {
  return (
    <div className="free-text__line-container">
      <Icon icon={icon} />
      <div className="free-text__line">
        {text.map((elt: string | FreeTextElementType) => (
          <FreeTextElement elt={elt} key={getKey(elt)} />
        ))}
      </div>
    </div>
  );
};

export interface FreeTextType {
  icon?: string;
  text: (string | FreeTextElementType)[];
}

interface FreeTextProps {
  className?: string;
  lines: FreeTextType | FreeTextType[];
}

const FreeText = ({ className, lines }: FreeTextProps) => {
  const wrappedLines = Array.isArray(lines) ? lines : [lines];

  return (
    <div className={cx("free-text", className)}>
      {wrappedLines.map((line) => (
        <FreeTextLine key={weakKey(line)} icon={line.icon} text={line.text} />
      ))}
    </div>
  );
};

export default FreeText;
