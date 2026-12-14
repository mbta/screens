import initSentry from "Util/sentry";
initSentry("pre_fare");

import initCssHealthCheck from "Util/css_health";
initCssHealthCheck("pre_fare");

import initFullstory from "Util/fullstory";
initFullstory();

import "../../css/pre_fare.scss";

import { StrictMode, type JSX } from "react";
import { createRoot } from "react-dom/client";
import { BrowserRouter as Router, Route, Routes } from "react-router";
import ScreenPage from "Components/screen_page";
import {
  ResponseMapper,
  ResponseMapperContext,
  BlinkConfig,
  BlinkConfigContext,
  LOADING_LAYOUT,
} from "Components/screen_container";
import { MappingContext } from "Components/widget";

import Placeholder from "Components/placeholder";
import NormalScreen from "Components/lcd/normal_screen";
import NormalBodyDuo from "Components/lcd/normal_body_duo";
import NormalBodyLeft from "Components/pre_fare/normal_body_left";
import NormalBodyRight from "Components/pre_fare/normal_body_right";
import EvergreenContent from "Components/evergreen_content";
import NormalHeader from "Components/lcd/normal_header";
import OneLarge from "Components/pre_fare/flex/one_large";
import TwoMedium from "Components/pre_fare/flex/two_medium";
import BodyLeftTakeover from "Components/pre_fare/body_left_takeover";
import BodyLeftFlex from "Components/pre_fare/body_left_flex";
import BodyRightTakeover from "Components/pre_fare/body_right_takeover";
import BodyTakeoverDuo from "Components/lcd/body_takeover_duo";
import ScreenDuoTakeover from "Components/lcd/screen_duo_takeover";
import ScreenSplitTakeover from "Components/lcd/screen_split_takeover";
import ElevatorStatus from "Components/elevator_status";
import LcdSubwayStatus from "Components/subway_status/lcd_subway_status";
import ReconstructedAlert from "Components/reconstructed_alert";
import NoDataDuo from "Components/lcd/no_data_duo";
import PageLoadNoDataDuo from "Components/lcd/page_load_no_data_duo";
import ReconstructedTakeover from "Components/reconstructed_takeover";
import MultiScreenPage from "Components/multi_screen_page";
import SimulationScreenPage from "Components/pre_fare/simulation_screen_page";
import PreFareSingleScreenAlert from "Components/pre_fare_single_screen_alert";
import Departures from "Components/departures";
import { Provider as CurrentPageProvider } from "Context/current_page_provider";

const TYPE_TO_COMPONENT = {
  // Slots
  screen_normal: NormalScreen,
  screen_takeover: ScreenDuoTakeover,
  screen_split_takeover: ScreenSplitTakeover,
  body_normal: NormalBodyDuo,
  body_takeover: BodyTakeoverDuo,
  body_left_normal: NormalBodyLeft,
  body_left_takeover: BodyLeftTakeover,
  body_left_flex: BodyLeftFlex,
  body_right_normal: NormalBodyRight,
  body_right_takeover: BodyRightTakeover,
  normal_header: NormalHeader,
  one_large: OneLarge,
  two_medium: TwoMedium,
  // Widgets
  placeholder: Placeholder,
  evergreen_content: EvergreenContent,
  elevator_status: ElevatorStatus,
  subway_status: LcdSubwayStatus,
  no_data: NoDataDuo,
  page_load_no_data: PageLoadNoDataDuo,
  reconstructed_large_alert: ReconstructedAlert,
  single_screen_alert: PreFareSingleScreenAlert,
  reconstructed_takeover: ReconstructedTakeover,
  departures: Departures,
};

const NO_DATA_LAYOUT = {
  full_duo_screen: {
    type: "no_data",
    show_alternatives: true,
  },
  type: "screen_takeover",
};

const responseMapper: ResponseMapper = (apiResponse) => {
  switch (apiResponse.state) {
    case "success":
    case "simulation_success":
      return apiResponse.data;
    case "disabled":
    case "failure":
      return NO_DATA_LAYOUT;
    case "loading":
      return LOADING_LAYOUT;
  }
};

const blinkConfig: BlinkConfig = {
  refreshesPerBlink: 15,
  durationMs: 34,
};

const App = (): JSX.Element => {
  return (
    <CurrentPageProvider>
      <MappingContext.Provider value={TYPE_TO_COMPONENT}>
        <ResponseMapperContext.Provider value={responseMapper}>
          <BlinkConfigContext.Provider value={blinkConfig}>
            <Router basename="v2/screen">
              <Routes>
                <Route path="pre_fare_v2" element={<MultiScreenPage />} />
                <Route path=":id" element={<ScreenPage />} />

                <Route
                  path=":id/simulation"
                  element={<SimulationScreenPage />}
                />
              </Routes>
            </Router>
          </BlinkConfigContext.Provider>
        </ResponseMapperContext.Provider>
      </MappingContext.Provider>
    </CurrentPageProvider>
  );
};

const root = createRoot(document.getElementById("app")!);
root.render(
  <StrictMode>
    <App />
  </StrictMode>,
);
