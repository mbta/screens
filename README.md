# Screens

This application serves real-time information to all of our browser-based screens posted at stops and stations around the system.

If you're looking for the applications that control the LED countdown clocks and the in-station PA system, please see [mbta/realtime_signs](https://github.com/mbta/realtime_signs) and [mbta/signs_ui](https://github.com/mbta/signs_ui).

Some examples of the various client apps, as of January 2023:

| screen type (click for a sample screenshot) | description                                                                                                                   |
| ------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| [Bus E-Ink][bus_eink sample]                | solar-powered E-Ink screens at bus stops                                                                                      |
| [Green Line E-Ink][gl_eink sample]          | solar-powered E-Ink screens at surface-level Green Line stops                                                                 |
| [Bus corridor LCD][bus_shelter sample]      | currently used at stops on the Columbus Ave bus corridor                                                                      |
| [Multimodal LCD][solari sample]             | used at high-traffic transfer stations served by many routes/modes                                                            |
| [Pre-fare duo LCD][pre_fare sample]         | posted outside of fare gates at rapid transit stations; content is split across two portrait-oriented 1080p physical displays |
| ["Digital Urban Panel" LCD][dup sample]     | content appears in rotation with ads on screens posted outside rapid transit station entrances                                |

and more to come!

## Getting Started

See [`docs/getting_started.md`](docs/getting_started.md).

## Screen Config API Auth

The `api/screen_configs` endpoints require a valid Bearer token included in an `Authorization` header. This can be obtained from a member of the screens team if there's a need to access these APIs.

## Architecture

On <sup>almost</sup> all of our screen types, we use a common "framework" to fetch relevant real-time info for the screen's location, and then determine which pieces of info are most important to riders from moment to moment.

Check out [ARCHITECTURE.md](/ARCHITECTURE.md) for an overview of the application architecture, as well as links to further more detailed documentation.

## Schedule-based headways

The supervised Headways runtime loads current and next service-day schedules for
supported screen departure sections, then refreshes them periodically. It keeps
the previous publication if a refresh fails; refresh failures are logged.
`Headways.status/0` reports its load state and coverage. The runtime starts with
automatic refresh disabled in tests.

`Screens.HeadwaysV3.schedules_for_headways/0` defaults to the current MBTA
service date; pass a `Date` to request another service date.

In development, RDS updates `priv/local/headways_comparison.csv` by parent station,
route set, and direction. Existing rows without a direction are marked `N/A`
until that station and route set are observed again.

## Packaging the DUP app

The DUP screens require the client app to be packaged into a single HTML file rather than dynamically served from our Phoenix server.

You can find instructions on the DUP packaging process [here](assets/src/components/dup/README.md).

## Version upgrade guide

You can find some hopefully useful notes on upgrading the project's Elixir version, and possibly other upgrades, [here](docs/version_upgrade.md).

[bus_eink sample]: /docs/assets/sample_app_screenshots/bus_eink.png
[gl_eink sample]: /docs/assets/sample_app_screenshots/gl_eink.png
[bus_shelter sample]: /docs/assets/sample_app_screenshots/bus_shelter.png
[solari sample]: /docs/assets/sample_app_screenshots/solari.png
[pre_fare sample]: /docs/assets/sample_app_screenshots/pre_fare.png
[dup sample]: /docs/assets/sample_app_screenshots/dup.png
