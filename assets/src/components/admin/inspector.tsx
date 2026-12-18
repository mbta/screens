import {
  type ComponentType,
  type RefObject,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
} from "react";
import { useLocation, useNavigate } from "react-router";

import AdminForm from "./admin_form";

import { type AudioConfig } from "Components/screen_container";

import {
  fetch,
  withInFlight,
  commitScreenConfigChanges,
  SCREEN_APPS,
  type Config,
  type Screen,
  type ScreenWithId,
} from "Util/admin";

import {
  type Message,
  INSPECTOR_FRAME_NAME,
  sendMessage,
  useReceiveMessage,
} from "Util/inspector";

const APP_IDS = new Set(Object.keys(SCREEN_APPS));

const MAX_SSML_BILLED_CHARS = 3000;
const MAX_SSML_TOTAL_CHARS = 6000;

const buildIframeUrl = (screen: ScreenWithId | null, isSimulation: boolean) => {
  if (screen) {
    const pathSuffix = isSimulation ? "/simulation" : "";
    const url = new URL(
      `/v2/screen/${screen.id}${pathSuffix}`,
      location.origin.toString(),
    );

    return url.toString();
  } else {
    return "about:blank";
  }
};

const Inspector: ComponentType = () => {
  const [config, setConfig] = useState<Config | null>(null);
  const [frameLoadedAt, setFrameLoadedAt] = useState(0);
  const [isLoading, setIsLoading] = useState(false);
  const [isControlsCollapsed, setIsControlsCollapsed] = useState(false);

  const reloadConfig = () => {
    withInFlight(setIsLoading, async () => {
      const response = await fetch.get("/api/admin");
      const config: Config = JSON.parse(response.config);
      setConfig(config);
    });
  };

  useEffect(reloadConfig, []);

  const onScreenUpdated = (screenId, newConfig) => {
    if (config) {
      setConfig({
        ...config,
        screens: { ...config.screens, [screenId]: newConfig },
      });
    }
  };

  const { search } = useLocation();
  const urlParams = new URLSearchParams(search);
  const screenId = urlParams.get("id");

  const screen: ScreenWithId | null =
    config && screenId
      ? { id: screenId, config: config.screens[screenId] }
      : null;

  const [isSimulation, setIsSimulation] = useState(false);

  const iframeUrl = buildIframeUrl(screen, isSimulation);

  const frameRef = useRef<HTMLIFrameElement>(null);

  const reloadFrame = () => frameRef.current?.contentWindow?.location.reload();

  const sendToFrame = (message: Message) => {
    const frameWindow = frameRef.current?.contentWindow;
    if (frameWindow) sendMessage(frameWindow, message);
  };

  const [zoom, setZoom] = useState(0.5);
  const adjustFrame = () => adjustScreenFrame(frameRef, isSimulation, zoom);
  useLayoutEffect(adjustFrame, [isSimulation, zoom]);

  return (
    <main
      className={`inspector${isControlsCollapsed ? " inspector--controls-collapsed" : ""}`}
    >
      <div
        className={`inspector__controls${isControlsCollapsed ? " inspector__controls--collapsed" : ""}`}
        id="inspector-controls"
        aria-hidden={isControlsCollapsed}
      >
        <h1>Inspector</h1>

        <div>
          <button disabled={isLoading} onClick={reloadConfig}>
            🔄 Reload Configuration
          </button>
        </div>

        {config && (
          <>
            <ScreenSelector
              config={config}
              screen={screen}
              isSimulation={isSimulation}
              setIsSimulation={setIsSimulation}
            />

            {screen && (
              <>
                <ConfigControls
                  config={config}
                  screen={screen}
                  isLoading={isLoading}
                  onUpdated={(config) => onScreenUpdated(screen.id, config)}
                />
                <ViewControls
                  zoom={zoom}
                  setZoom={setZoom}
                  isSimulation={isSimulation}
                />
                <DataControls
                  // Reset when the iframe reloads, since the screen will no
                  // longer be aware of previously-sent inspector messages
                  key={"data-controls-" + frameLoadedAt}
                  screenId={screen.id}
                  sendToFrame={sendToFrame}
                />
                <AudioControls
                  // Reset any active audio playback when a new screen loads
                  key={"audio-controls-" + frameLoadedAt}
                  screen={screen}
                />
              </>
            )}
          </>
        )}
      </div>

      <div className="inspector__screen">
        <div className="inspector__screen__toolbar">
          <button
            className="inspector__controls-toggle"
            aria-controls="inspector-controls"
            aria-expanded={!isControlsCollapsed}
            onClick={() => setIsControlsCollapsed(!isControlsCollapsed)}
          >
            <span
              className="inspector__controls-toggle__icon"
              aria-hidden="true"
            >
              ☰
            </span>
          </button>
          <button onClick={reloadFrame}>🔄</button>
          <input disabled value={iframeUrl} />
        </div>

        <iframe
          className={isSimulation ? "simulation" : undefined}
          name={INSPECTOR_FRAME_NAME}
          onLoad={() => {
            adjustFrame();
            setFrameLoadedAt(Date.now());
          }}
          ref={frameRef}
          src={iframeUrl}
        ></iframe>
      </div>
    </main>
  );
};

const ScreenSelector: ComponentType<{
  config: Config;
  screen: ScreenWithId | null;
  isSimulation: boolean;
  setIsSimulation: (value: boolean) => void;
}> = ({ config, screen, isSimulation, setIsSimulation }) => {
  const navigate = useNavigate();
  const { pathname, search } = useLocation();

  const navigateToScreen = (id) => {
    const params = new URLSearchParams(search);
    params.set("id", id);
    navigate({ pathname, search: params.toString() });
  };

  const screensByType: Record<string, ScreenWithId[]> = Object.entries(
    config.screens,
  )
    .filter(([, { app_id }]) => APP_IDS.has(app_id))
    .sort(([idA], [idB]) => idA.localeCompare(idB))
    .reduce((groups, [id, config]) => {
      groups[config.app_id] ||= [];
      groups[config.app_id].push({ id, config });
      return groups;
    }, {});

  const selectEntries: [string, ScreenWithId[]][] = Object.entries(
    screensByType,
  ).sort(([typeA], [typeB]) => typeA.localeCompare(typeB));

  return (
    <fieldset>
      <legend>Screen</legend>

      <select
        value={screen?.id}
        onChange={(event) => navigateToScreen(event.target.value)}
      >
        <option></option>
        {selectEntries.map(([type, screens]) => (
          <optgroup label={type} key={type}>
            {screens.map(({ id, config: { name } }) => (
              <option value={id} key={id}>
                {id}
                {name ? ` · ${name}` : ""}
              </option>
            ))}
          </optgroup>
        ))}
      </select>

      <label>
        <input
          type="checkbox"
          checked={isSimulation}
          onChange={() => setIsSimulation(!isSimulation)}
        />
        Screenplay simulation
      </label>
    </fieldset>
  );
};

const ConfigControls: ComponentType<{
  config: Config | null;
  screen: ScreenWithId;
  isLoading: boolean;
  onUpdated: (newConfig: Screen) => void;
}> = ({ config, screen, isLoading, onUpdated }) => {
  const [editableConfig, setEditableConfig] = useState<Screen | null>(null);
  const [isRequestingReload, setIsRequestingReload] = useState(false);
  const dialogRef = useRef<HTMLDialogElement>(null);

  const closeDialog = () => {
    dialogRef.current?.close();
    setEditableConfig(null);
  };

  const isDisabled = isLoading || isRequestingReload;

  const handleConfirmEdit = async (editedConfig: Screen) => {
    if (!config)
      return { success: false, error: "No current configuration found." };

    const updatedConfig: Config = {
      ...config,
      screens: { ...config.screens, [screen.id]: editedConfig },
    };

    const response = await commitScreenConfigChanges(
      [screen.id],
      [],
      updatedConfig,
    );

    return response;
  };

  return (
    <fieldset>
      <legend>Configuration</legend>

      <div>
        <button
          disabled={isDisabled}
          onClick={() => {
            setEditableConfig(screen.config);
            dialogRef.current?.showModal();
          }}
        >
          Edit Config
        </button>

        <button
          disabled={isDisabled}
          onClick={() => {
            setIsRequestingReload(true);
            fetch
              .post("/api/admin/refresh", { screen_ids: [screen.id] })
              .then(() => alert("Scheduled a reload for this screen."))
              .finally(() => setIsRequestingReload(false));
          }}
        >
          Schedule Page Reload
        </button>
      </div>

      <dialog className="inspector__modal" ref={dialogRef}>
        <button
          className="inspector__modal__close-button"
          onClick={closeDialog}
        >
          × Cancel
        </button>

        <p>
          ⚠️ <b>Warning:</b> This will update the live config for this screen.
        </p>

        {editableConfig && (
          <AdminForm
            fetchConfig={async () => editableConfig}
            validatePath={`/api/admin/screens/validate/${screen.id}`}
            onConfirm={handleConfirmEdit}
            onUpdated={(newConfig) => {
              alert("Config updated successfully.");
              closeDialog();
              onUpdated(newConfig);
            }}
          />
        )}
      </dialog>
    </fieldset>
  );
};

const ViewControls: ComponentType<{
  zoom: number;
  setZoom: (zoom: number) => void;
  isSimulation: boolean;
}> = ({ zoom, setZoom, isSimulation }) => {
  const defaultZoom = isSimulation ? 1.0 : 0.5;
  useEffect(() => setZoom(defaultZoom), [defaultZoom, setZoom]);

  return (
    <fieldset>
      <legend>View</legend>

      <div>
        <button disabled={zoom <= 0.25} onClick={() => setZoom(zoom - 0.25)}>
          ➖
        </button>
        <button onClick={() => setZoom(zoom + 0.25)}>➕</button>
        <button onClick={() => setZoom(defaultZoom)}>Reset</button>
        <div>({zoom}x)</div>
      </div>
    </fieldset>
  );
};

const DataControls: ComponentType<{
  screenId: string;
  sendToFrame: (message: Message) => void;
}> = ({ screenId, sendToFrame }) => {
  const [nextRefreshIn, setNextRefreshIn] = useState<number>(0);
  const [isRefreshEnabled, setIsRefreshEnabled] = useState(true);
  const [isRefreshing, setIsRefreshing] = useState(false);

  useReceiveMessage((message) => {
    if (message.type === "data_refreshed") {
      const nextRefresh = Date.now() + message.ttl * 1000;
      setNextRefreshIn(Math.round((nextRefresh - Date.now()) / 1000));
      setIsRefreshing(false);
    }
  });

  useEffect(() => {
    const interval = setInterval(
      () => setNextRefreshIn((seconds) => seconds - 1),
      1000,
    );
    return () => clearInterval(interval);
  }, []);

  const forceRefresh = async () => {
    setIsRefreshing(true);
    const json = await fetch.delete(`/api/admin/cache/${screenId}`);
    if (json.success) {
      sendToFrame({ type: "refresh_data" });
    } else {
      window.alert(`Failed to clear screen data cache: ${json.error}`);
      setIsRefreshing(false);
    }
  };

  const updateIsRefreshEnabled = (isEnabled: boolean) => {
    setIsRefreshEnabled(isEnabled);
    sendToFrame({ type: "set_refresh_paused", isPaused: !isEnabled });
    if (isEnabled) sendToFrame({ type: "refresh_data" });
  };

  return (
    <>
      <fieldset>
        <legend>Data</legend>

        <label>
          <input
            type="checkbox"
            checked={isRefreshEnabled}
            onChange={(event) => updateIsRefreshEnabled(event.target.checked)}
          />
          Enable auto refresh
        </label>

        <div>
          ⏱️{" "}
          {isRefreshEnabled ? `Next refresh in ${nextRefreshIn} seconds` : "—"}
        </div>

        <div>
          <button disabled={isRefreshing} onClick={forceRefresh}>
            Force Refresh
          </button>
        </div>
      </fieldset>
    </>
  );
};

const AudioControls: ComponentType<{ screen: ScreenWithId }> = ({ screen }) => {
  const [config, setConfig] = useState<AudioConfig | null | undefined>();
  // To bypass browser caching, we add a meaningless query param to the URL of
  // the <audio> element, based on the timestamp the Play button was clicked.
  const [playingAt, setPlayingAt] = useState<Date | null>(null);
  const [ssml, setSSML] = useState<string | null>(null);
  const dialogRef = useRef<HTMLDialogElement>(null);

  useEffect(
    () => (ssml ? dialogRef.current?.showModal() : dialogRef.current?.close()),
    [dialogRef, ssml],
  );

  useReceiveMessage((message) => {
    if (message.type === "audio_config") setConfig(message.config);
  });

  const audioPath = SCREEN_APPS[screen.config.app_id].hasAudio
    ? `/v2/audio/${screen.id}`
    : null;

  const ssmlTotalChars = ssml ? ssml.length : 0;
  const ssmlBilledChars = ssml
    ? new DOMParser().parseFromString(ssml, "text/xml").documentElement
        .textContent!.length
    : 0;

  return (
    <fieldset>
      <legend>Audio</legend>

      {audioPath ? (
        <>
          <div>
            <button
              onClick={() => {
                setSSML("Loading...");
                fetch.text(`${audioPath}/debug`).then((text) => setSSML(text));
              }}
            >
              Show SSML
            </button>

            <button onClick={() => setPlayingAt(new Date())}>
              {playingAt ? "🔄 Refresh Audio" : "▶️ Play Audio"}
            </button>
          </div>

          <dialog className="inspector__modal" ref={dialogRef}>
            <button
              className="inspector__modal__close-button"
              onClick={() => setSSML(null)}
            >
              × Close
            </button>
            <p>
              {ssmlBilledChars > MAX_SSML_BILLED_CHARS ? "⚠️ " : "✅ "}
              <b>{ssmlBilledChars}</b> / {MAX_SSML_BILLED_CHARS} billed chars
              <br />
              {ssmlTotalChars > MAX_SSML_TOTAL_CHARS ? "⚠️ " : "✅ "}
              <b>{ssmlTotalChars}</b> / {MAX_SSML_TOTAL_CHARS} total chars
            </p>
            <div className="inspector__modal__ssml">{ssml}</div>
          </dialog>

          {playingAt && (
            <audio
              controls
              autoPlay={true}
              onEnded={() => setPlayingAt(null)}
              src={`${audioPath}/readout.mp3?at=${playingAt.getTime()}`}
            />
          )}

          {config !== undefined && (
            <div>
              {config ? (
                <span>
                  🔈 Plays every <b>{config.readoutIntervalMinutes}</b> minutes
                  (offset <b>{config.intervalOffsetSeconds}</b> seconds)
                </span>
              ) : (
                "🔇 No periodic audio readout"
              )}
            </div>
          )}
        </>
      ) : (
        <div>Not supported on this screen</div>
      )}
    </fieldset>
  );
};

const adjustScreenFrame = (
  ref: RefObject<HTMLIFrameElement | null>,
  isSimulation: boolean,
  zoom: number,
) => {
  if (ref.current?.contentWindow) {
    const doc = ref.current.contentWindow.document;
    let style = doc.getElementById("inspector-injected-style");

    if (!style) {
      style = doc.createElement("style");
      style.id = "inspector-injected-style";
      doc.head.appendChild(style);
    }

    const className = isSimulation
      ? "simulation-screen-scrolling-container"
      : "screen-container";

    style.innerHTML = `
      .screen-container {
        margin: unset;
      }
      .simulation-screen-centering-container {
        justify-content: unset;
      }
      .${className} {
        transform: scale(${zoom});
        transform-origin: top left;
      }
    `;

    ref.current.height = doc.body.scrollHeight.toString();
    ref.current.width = doc.body.scrollWidth.toString();
  }
};

export default Inspector;
