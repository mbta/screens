defmodule Screens.V2.WidgetInstance.DeparturesTest do
  use ExUnit.Case, async: true

  alias Screens.Departures.Departure
  alias Screens.Predictions.Prediction
  alias Screens.Routes.Route
  alias Screens.Schedules.Schedule
  alias Screens.Stops.Stop
  alias Screens.Trips.Trip
  alias Screens.V2.{Departure, WidgetInstance}
  alias Screens.V2.WidgetInstance.Departures
  alias Screens.V2.WidgetInstance.Departures.{NoServiceSection, OvernightSection}
  alias ScreensConfig.Departures.Header.WayfindingInformation
  alias ScreensConfig.Schedule, as: ScheduleConfig

  alias Screens.V2.WidgetInstance.Departures.{
    HeadwaySection,
    NoDataSection,
    NormalSection
  }

  alias Screens.V2.WidgetInstance.Serializer.RoutePill
  alias Screens.Vehicles.Vehicle
  alias ScreensConfig.Departures.Header
  alias ScreensConfig.Departures.Layout
  alias ScreensConfig.{FreeTextLine, Screen}
  alias ScreensConfig.Screen.{BusShelter, PreFare}

  import Screens.TestSupport.NormalSectionRowBuilder
  import Screens.TestSupport.RouteBuilder

  describe "priority/1" do
    test "returns 2" do
      instance = %Departures{sections: []}
      assert [2] == WidgetInstance.priority(instance)
    end
  end

  describe "serialize_section/3" do
    setup do
      wayfinding_info = %WayfindingInformation{
        image_path: "testing/wayfinding/image.png",
        schedule: []
      }

      section = %NormalSection{
        rows: [],
        layout: %Layout{},
        header: %Header{
          title: "Simple Test Header",
          arrow: :n,
          read_as: "Special read-as text",
          wayfinding_information: wayfinding_info
        }
      }

      %{
        bus_shelter_screen: %Screen{
          app_id: :bus_shelter_v2,
          vendor: :lg_mri,
          device_id: "TEST",
          name: "TEST",
          app_params: nil
        },
        now: ~U[2020-01-01T00:00:00Z],
        section: section
      }
    end

    defp update_wayfinding_in_section(section, updated_wayfinding_info) do
      update_in(
        section,
        [Access.key(:header, %{}), Access.key(:wayfinding_information, %{})],
        fn wayfinding_info -> struct!(wayfinding_info, updated_wayfinding_info) end
      )
    end

    defp build_departure(id, route, departure_time, headsign \\ "Ruggles") do
      %Departure{
        prediction: %Prediction{
          id: id,
          departure_time: departure_time,
          route: route,
          trip: %Trip{headsign: headsign, direction_id: 1},
          stop: %Stop{}
        }
      }
    end

    defp bus_section(rows, grouping_type \\ :time) do
      %NormalSection{
        rows: rows,
        layout: %Layout{},
        header: %Header{title: "Section Header"},
        grouping_type: grouping_type,
        mode: :bus
      }
    end

    defp cr_departure(
           id,
           route,
           departure_time,
           headsign \\ "South Station",
           direction_id \\ 1
         ) do
      %Departure{
        prediction: %Prediction{
          id: id,
          departure_time: departure_time,
          route: route,
          trip: %Trip{headsign: headsign, direction_id: direction_id},
          stop: %Stop{}
        }
      }
    end

    defp cr_section(rows, grouping_type \\ :time) do
      %NormalSection{
        rows: rows,
        layout: %Layout{},
        header: %Header{title: "Section Header"},
        grouping_type: grouping_type,
        mode: :cr
      }
    end

    test "returns serialized normal_section", %{bus_shelter_screen: bus_shelter_screen, now: now} do
      section = %NormalSection{rows: [], layout: %Layout{}, header: %Header{}}

      assert %{type: :normal_section, rows: []} =
               Departures.serialize_section(section, bus_shelter_screen, now)
    end

    test "returns serialized normal_section with a header if a header exists", %{
      bus_shelter_screen: bus_shelter_screen,
      now: now
    } do
      section = %NormalSection{
        rows: [],
        layout: %Layout{},
        header: %Header{
          title: "Simple Test Header",
          arrow: :n,
          read_as: "Special read-as text"
        }
      }

      assert %{
               type: :normal_section,
               header: %{title: "Simple Test Header", arrow: :n, read_as: "Special read-as text"}
             } = Departures.serialize_section(section, bus_shelter_screen, now)
    end

    test "returns serialized normal_section with wayfinding information if it exists", %{
      bus_shelter_screen: bus_shelter_screen,
      now: now,
      section: section
    } do
      start_dt = DateTime.add(now, -1)
      end_dt = DateTime.add(now, 1)
      expected_start = DateTime.to_iso8601(start_dt)
      expected_end = DateTime.to_iso8601(end_dt)

      section =
        update_wayfinding_in_section(section, %{
          schedule: [
            %ScheduleConfig{
              start_dt: start_dt,
              end_dt: end_dt
            }
          ]
        })

      assert %{
               type: :normal_section,
               header: %{
                 title: "Simple Test Header",
                 arrow: :n,
                 read_as: "Special read-as text",
                 wayfinding_information: %{
                   image_path:
                     "https://mbta-screens.s3.amazonaws.com/screens-local/testing/wayfinding/image.png",
                   schedule: [
                     %{
                       start_dt: ^expected_start,
                       end_dt: ^expected_end
                     }
                   ]
                 }
               }
             } = Departures.serialize_section(section, bus_shelter_screen, now)
    end

    test "doesn't display wayfinding image when the schedule is empty", %{
      bus_shelter_screen: bus_shelter_screen,
      now: now,
      section: section
    } do
      section = update_wayfinding_in_section(section, %{schedule: []})

      assert %{
               header: %{wayfinding_information: %{image_path: nil}}
             } = Departures.serialize_section(section, bus_shelter_screen, now)
    end

    test "sets the wayfinding info when the schedule has nil start & end times", %{
      bus_shelter_screen: bus_shelter_screen,
      now: now,
      section: section
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [%ScheduleConfig{start_dt: nil, end_dt: nil}]
        })

      assert %{
               header: %{
                 wayfinding_information: %{
                   image_path:
                     "https://mbta-screens.s3.amazonaws.com/screens-local/testing/wayfinding/image.png"
                 }
               }
             } = Departures.serialize_section(section, bus_shelter_screen, now)
    end

    test "sets the wayfinding info when the schedule has a start time before now", %{
      bus_shelter_screen: bus_shelter_screen,
      now: now,
      section: section
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [%ScheduleConfig{start_dt: DateTime.add(now, -1), end_dt: nil}]
        })

      assert %{
               header: %{
                 wayfinding_information: %{
                   image_path:
                     "https://mbta-screens.s3.amazonaws.com/screens-local/testing/wayfinding/image.png"
                 }
               }
             } = Departures.serialize_section(section, bus_shelter_screen, now)
    end

    test "sets the wayfinding info to nil when the schedule has a start time after now", %{
      bus_shelter_screen: bus_shelter_screen,
      now: now,
      section: section
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [%ScheduleConfig{start_dt: DateTime.add(now, 1), end_dt: nil}]
        })

      assert %{
               header: %{
                 wayfinding_information: %{
                   image_path: nil
                 }
               }
             } = Departures.serialize_section(section, bus_shelter_screen, now)
    end

    test "sets wayfinding info when the schedule has an end time after now", %{
      bus_shelter_screen: bus_shelter_screen,
      now: now,
      section: section
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [%ScheduleConfig{start_dt: nil, end_dt: DateTime.add(now, 1)}]
        })

      assert %{
               header: %{
                 wayfinding_information: %{
                   image_path:
                     "https://mbta-screens.s3.amazonaws.com/screens-local/testing/wayfinding/image.png"
                 }
               }
             } = Departures.serialize_section(section, bus_shelter_screen, now)
    end

    test "sets wayfinding info to nil when the schedule has an end time before now", %{
      bus_shelter_screen: bus_shelter_screen,
      now: now,
      section: section
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [%ScheduleConfig{start_dt: nil, end_dt: DateTime.add(now, -1)}]
        })

      assert %{
               header: %{
                 wayfinding_information: %{
                   image_path: nil
                 }
               }
             } = Departures.serialize_section(section, bus_shelter_screen, now)
    end

    test "sets wayfinding info when the schedule is inside of a schedule window", %{
      bus_shelter_screen: bus_shelter_screen,
      now: now,
      section: section
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [
            %ScheduleConfig{start_dt: DateTime.add(now, -1), end_dt: DateTime.add(now, 1)}
          ]
        })

      assert %{
               header: %{
                 wayfinding_information: %{
                   image_path:
                     "https://mbta-screens.s3.amazonaws.com/screens-local/testing/wayfinding/image.png"
                 }
               }
             } = Departures.serialize_section(section, bus_shelter_screen, now)
    end

    test "sets wayfinding info when any schedule applies", %{
      bus_shelter_screen: bus_shelter_screen,
      now: now,
      section: section
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [
            %ScheduleConfig{start_dt: DateTime.add(now, -2), end_dt: DateTime.add(now, -1)},
            %ScheduleConfig{start_dt: now, end_dt: DateTime.add(now, 1)}
          ]
        })

      assert %{
               header: %{
                 wayfinding_information: %{
                   image_path:
                     "https://mbta-screens.s3.amazonaws.com/screens-local/testing/wayfinding/image.png"
                 }
               }
             } = Departures.serialize_section(section, bus_shelter_screen, now)
    end

    test "sets wayfinding info to nil when it is outside of the schedule window", %{
      bus_shelter_screen: bus_shelter_screen,
      now: now,
      section: section
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [
            %ScheduleConfig{start_dt: DateTime.add(now, -2), end_dt: DateTime.add(now, -1)}
          ]
        })

      assert %{
               header: %{
                 wayfinding_information: %{
                   image_path: nil
                 }
               }
             } = Departures.serialize_section(section, bus_shelter_screen, now)
    end

    test "returns serialized normal_section with notice", %{
      bus_shelter_screen: bus_shelter_screen,
      now: now
    } do
      section = %NormalSection{
        rows: [%FreeTextLine{icon: nil, text: []}],
        layout: %Layout{},
        header: %Header{}
      }

      assert %{type: :normal_section, rows: [%{type: :notice_row, text: %{icon: nil, text: []}}]} =
               Departures.serialize_section(section, bus_shelter_screen, now)
    end
  end

  describe "serialize_section/4" do
    setup do
      %{
        dup_screen: %Screen{
          app_id: :dup_v2,
          vendor: :outfront,
          device_id: "TEST",
          name: "TEST",
          app_params: nil
        },
        bus_shelter_screen: %Screen{
          app_id: :bus_shelter_v2,
          vendor: :lg_mri,
          device_id: "TEST",
          name: "TEST",
          app_params: nil
        },
        pre_fare_screen: %Screen{
          app_id: :pre_fare_v2,
          vendor: :vendor,
          device_id: "TEST",
          name: "TEST",
          app_params: nil
        },
        now: ~U[2020-01-01T00:00:00Z]
      }
    end

    test "returns serialized no_service_section for one configured section", %{
      dup_screen: dup_screen,
      now: now
    } do
      section = %NoServiceSection{
        header: %Header{},
        headsign: nil,
        routes: [%Route{id: "Red"}]
      }

      assert %{
               type: :no_service_section,
               header: %{
                 arrow: nil,
                 read_as: nil,
                 subtitle: nil,
                 title: nil,
                 wayfinding_information: nil
               },
               text: %{icon: :red, text: ["No service today"]},
               with_headsign: false
             } = Departures.serialize_section(section, dup_screen, now, false)
    end

    test "serializes CR no-service and overnight sections with and without a headsign", %{
      dup_screen: screen,
      now: now
    } do
      providence = route(id: "CR-Providence", type: :rail)
      franklin = route(id: "CR-Franklin", type: :rail)

      for {section_type, type, message} <- [
            {NoServiceSection, :no_service_section, "No service today"},
            {OvernightSection, :overnight_section, "Service ended"}
          ],
          routes <- [[providence], [providence, franklin]],
          {headsign, expected_text, with_headsign} <- [
            {nil, [message], false},
            {"South Station", [%{format: :bold, text: "South Station"}], true}
          ] do
        section = struct(section_type, header: %Header{}, headsign: headsign, routes: routes)

        assert %{
                 type: ^type,
                 text: %{icon: :cr, text: ^expected_text},
                 with_headsign: ^with_headsign
               } = Departures.serialize_section(section, screen, now, false)
      end
    end

    test "serializes an image path for a no_service_section", %{
      dup_screen: dup_screen,
      now: now
    } do
      start_dt = DateTime.add(now, -1)
      end_dt = DateTime.add(now, 1)
      expected_start = DateTime.to_iso8601(start_dt)
      expected_end = DateTime.to_iso8601(end_dt)

      section = %NoServiceSection{
        header: %Header{
          wayfinding_information: %WayfindingInformation{
            image_path: "testing/wayfinding/image.png",
            schedule: [
              %ScheduleConfig{
                start_dt: start_dt,
                end_dt: end_dt
              }
            ]
          }
        },
        headsign: nil,
        routes: [%Route{id: "Red"}]
      }

      assert %{
               header: %{
                 wayfinding_information: %{
                   image_path:
                     "https://mbta-screens.s3.amazonaws.com/screens-local/testing/wayfinding/image.png",
                   schedule: [
                     %{
                       start_dt: ^expected_start,
                       end_dt: ^expected_end
                     }
                   ]
                 }
               }
             } = Departures.serialize_section(section, dup_screen, now, false)
    end

    test "serializes an image path for an overnight_section", %{
      dup_screen: dup_screen,
      now: now
    } do
      start_dt = DateTime.add(now, -1)
      end_dt = DateTime.add(now, 1)
      expected_start = DateTime.to_iso8601(start_dt)
      expected_end = DateTime.to_iso8601(end_dt)

      section = %OvernightSection{
        header: %Header{
          wayfinding_information: %WayfindingInformation{
            image_path: "testing/wayfinding/image.png",
            schedule: [
              %ScheduleConfig{
                start_dt: start_dt,
                end_dt: end_dt
              }
            ]
          }
        },
        headsign: nil,
        routes: [%Route{id: "Red"}]
      }

      assert %{
               header: %{
                 wayfinding_information: %{
                   image_path:
                     "https://mbta-screens.s3.amazonaws.com/screens-local/testing/wayfinding/image.png",
                   schedule: [
                     %{
                       start_dt: ^expected_start,
                       end_dt: ^expected_end
                     }
                   ]
                 }
               }
             } =
               Departures.serialize_section(section, dup_screen, now, false)
    end

    test "returns serialized headway_section for one configured section", %{
      dup_screen: dup_screen,
      now: now
    } do
      section = %HeadwaySection{route: %Route{id: "Red"}, time_range: {1, 2}, headsign: "Test"}

      expected_text = %{
        icon: "subway-negative-black",
        text: [
          %{color: :red, text: "RED LINE"},
          %{special: :break},
          "Test trains every",
          %{format: :bold, text: "1-2"},
          "minutes"
        ]
      }

      assert %{type: :headway_section, text: expected_text, layout: :full_screen} ==
               Departures.serialize_section(section, dup_screen, now, true)
    end

    test "returns serialized headway_section for one configured section with Ashmont/Braintree headsign",
         %{
           dup_screen: dup_screen,
           now: now
         } do
      section = %HeadwaySection{
        route: %Route{id: "Red"},
        time_range: {1, 2},
        headsign: "Ashmont/Braintree"
      }

      expected_text = %{
        icon: "subway-negative-black",
        text: [
          %{color: :red, text: "RED LINE"},
          %{special: :break},
          "Ashmont/Braintree trains every",
          %{format: :bold, text: "1-2m"}
        ]
      }

      assert %{type: :headway_section, text: expected_text, layout: :full_screen} ==
               Departures.serialize_section(section, dup_screen, now, true)
    end

    test "returns serialized headway_section for multiple configured sections", %{
      dup_screen: dup_screen,
      now: now
    } do
      section = %HeadwaySection{route: %Route{id: "Red"}, time_range: {1, 2}, headsign: nil}

      expected_text = %{
        icon: :red,
        text: ["every", %{format: :bold, text: "1-2"}, "minutes"]
      }

      assert %{type: :headway_section, text: expected_text, layout: :row} ==
               Departures.serialize_section(section, dup_screen, now, false)
    end

    test "returns serialized headway_section for multiple configured sections with headsign", %{
      dup_screen: dup_screen,
      now: now
    } do
      section = %HeadwaySection{
        route: %Route{id: "Red"},
        time_range: {12, 15},
        headsign: "Alewife"
      }

      expected_text = %{
        icon: :red,
        text: [%{format: :bold, text: "Alewife"}, %{format: :small, text: "every 12-15m"}]
      }

      assert %{type: :headway_section, text: expected_text, layout: :row_with_headsign} ==
               Departures.serialize_section(section, dup_screen, now, false)
    end

    test "returns serialized no_data_section for subway/light rail", %{
      dup_screen: dup_screen,
      now: now
    } do
      section = %NoDataSection{mode: :ol}

      expected_text = %{
        icon: :orange,
        text: ["Updates unavailable"]
      }

      assert %{type: :no_data_section, text: expected_text} ==
               Departures.serialize_section(section, dup_screen, now, true)

      section = %NoDataSection{mode: :gl}

      expected_text = %{
        icon: :green,
        text: ["Updates unavailable"]
      }

      assert %{type: :no_data_section, text: expected_text} ==
               Departures.serialize_section(section, dup_screen, now, true)
    end

    test "returns serialized no_data_section for bus", %{
      dup_screen: dup_screen,
      now: now
    } do
      section = %NoDataSection{mode: :bus}

      expected_text = %{
        icon: :bus,
        text: ["Updates unavailable"]
      }

      assert %{type: :no_data_section, text: expected_text} ==
               Departures.serialize_section(section, dup_screen, now, true)
    end

    test "returns serialized no_data_section for SL", %{
      dup_screen: dup_screen,
      now: now
    } do
      section = %NoDataSection{mode: :sl}

      expected_text = %{
        icon: :silver,
        text: ["Updates unavailable"]
      }

      assert %{type: :no_data_section, text: expected_text} ==
               Departures.serialize_section(section, dup_screen, now, true)
    end

    test "returns serialized no_data_section for CR", %{
      dup_screen: dup_screen,
      now: now
    } do
      section = %NoDataSection{mode: :cr}

      expected_text = %{
        icon: :cr,
        text: ["Updates unavailable"]
      }

      assert %{type: :no_data_section, text: expected_text} ==
               Departures.serialize_section(section, dup_screen, now, true)
    end

    test "serializes sections with destination grouping", %{
      bus_shelter_screen: bus_shelter_screen,
      now: now
    } do
      rows = [
        %Departure{
          prediction: %Prediction{
            departure_time: ~U[2020-01-01T00:01:10Z],
            route: route(id: "Green-E", type: :subway),
            trip: %Trip{headsign: "Medford/Tufts", direction_id: 1},
            stop: %Stop{}
          }
        },
        %Departure{
          prediction: %Prediction{
            departure_time: ~U[2020-01-01T00:01:10Z],
            route: route(id: "Green-D", type: :subway),
            trip: %Trip{headsign: "Government Center", direction_id: 1},
            stop: %Stop{}
          }
        },
        %Departure{
          prediction: %Prediction{
            departure_time: ~U[2020-01-01T00:01:10Z],
            route: route(id: "Green-C", type: :subway),
            trip: %Trip{headsign: "Cleveland Circle", direction_id: 0},
            stop: %Stop{}
          }
        },
        %Departure{
          prediction: %Prediction{
            departure_time: ~U[2020-01-01T00:01:10Z],
            route: route(id: "Green-C", type: :subway),
            trip: %Trip{headsign: "Cleveland Circle", direction_id: 0},
            stop: %Stop{}
          }
        },
        %Departure{
          prediction: %Prediction{
            departure_time: ~U[2020-01-01T00:01:10Z],
            route: route(id: "Green-D", type: :subway),
            trip: %Trip{headsign: "Riverside", direction_id: 0},
            stop: %Stop{}
          }
        }
      ]

      start_dt = DateTime.add(now, -1)
      end_dt = DateTime.add(now, 1)
      expected_start = DateTime.to_iso8601(start_dt)
      expected_end = DateTime.to_iso8601(end_dt)

      section = %NormalSection{
        rows: rows,
        layout: %Layout{},
        header: %Header{
          title: "Section Header",
          wayfinding_information: %WayfindingInformation{
            image_path: "testing/wayfinding/image.png",
            schedule: [
              %ScheduleConfig{
                start_dt: start_dt,
                end_dt: end_dt
              }
            ]
          }
        },
        grouping_type: :destination
      }

      assert %{
               type: :normal_section,
               header: %{
                 wayfinding_information: %{
                   image_path:
                     "https://mbta-screens.s3.amazonaws.com/screens-local/testing/wayfinding/image.png",
                   schedule: [
                     %{
                       start_dt: ^expected_start,
                       end_dt: ^expected_end
                     }
                   ]
                 }
               },
               grouping_type: :destination,
               layout: %{
                 max: nil,
                 min: 2,
                 base: 4,
                 include_later: false
               },
               rows: [
                 %{headsign: %{headsigns: ["Medford/Tufts", "Medfd/Tufts"]}},
                 %{headsign: %{headsigns: ["Government Ctr", "Gov't Center", "Gov't Ctr"]}},
                 %{headsign: %{headsigns: ["Cleveland Circle", "Cleveland Cir", "Clvlnd Cir"]}},
                 %{headsign: %{headsigns: ["Riverside"]}}
               ]
             } =
               Departures.serialize_section(section, bus_shelter_screen, now, false)
    end

    test "serializes normal section with countdown and headway rows", %{
      dup_screen: dup_screen,
      now: now
    } do
      rows = [
        %Departure{
          prediction: %Prediction{
            id: "one",
            departure_time: ~U[2020-01-01T00:01:10Z],
            route: route(id: "Green-E", type: :subway),
            trip: %Trip{headsign: "Medford/Tufts", direction_id: 1},
            stop: %Stop{}
          }
        },
        headway_row(
          route: route(id: "Green-E", line: "line-Green", type: :subway),
          direction_id: 0,
          range: {20, 30},
          displayed_headsign: "Westbound"
        )
      ]

      section = %NormalSection{
        rows: rows,
        layout: %Layout{},
        header: %Header{title: "Section Header"},
        grouping_type: :time
      }

      assert %{
               type: :normal_section,
               rows: [
                 %{headsign: %{headsigns: ["Medford/Tufts", "Medfd/Tufts"]}},
                 %{
                   headsign: %{headsigns: ["Westbound"]},
                   direction_id: 0,
                   route: %{type: :text, text: "GL", color: :green},
                   times_with_crowding: [%{time: %{type: :status, pages: ["every 20-30m"]}}]
                 }
               ]
             } =
               Departures.serialize_section(section, dup_screen, now, false)
    end

    test "keeps matching countdown and headway rows separate on busways", %{now: now} do
      screen = struct(Screen, app_id: :busway_v2)
      route = route(id: "Green-D", type: :light_rail, line_id: "line-Green")

      departure = %Departure{
        prediction: %Prediction{
          id: "countdown",
          departure_time: DateTime.add(now, 60),
          route: route,
          trip: %Trip{headsign: "Riverside", direction_id: 0},
          stop: %Stop{}
        }
      }

      headway = %NormalSection.HeadwayRow{
        route: route,
        direction_id: 0,
        range: {7, 12},
        displayed_headsign: "Riverside"
      }

      for rows <- [[departure, headway], [headway, departure]] do
        section = %NormalSection{rows: rows, layout: %Layout{}, header: %Header{}}
        %{rows: serialized_rows} = Departures.serialize_section(section, screen, now)

        expected_times =
          Enum.map(rows, fn
            %Departure{} -> %{type: :minutes, minutes: 1}
            ^headway -> %{type: :headway, range: %{lo: 7, hi: 12}}
          end)

        assert Enum.map(serialized_rows, fn row ->
                 assert %{headsign: %{headsigns: ["Riverside"]}, direction_id: 0} = row
                 assert [%{time: time}] = row.times_with_crowding
                 time
               end) == expected_times
      end
    end

    test "serializes normal section with countdown and alert rows", %{
      pre_fare_screen: pre_fare_screen,
      now: now
    } do
      rows = [
        %Departure{
          prediction: %Prediction{
            id: "one",
            departure_time: ~U[2020-01-01T00:01:10Z],
            route: route(id: "Green-E", type: :subway),
            trip: %Trip{headsign: "Medford/Tufts", direction_id: 1},
            stop: %Stop{}
          }
        },
        alert_row(
          alert_id: "alert_id",
          effect: :shuttle,
          active_period: [{~U[2026-01-01T11:00:00Z], nil}],
          informed_entity_ids: ["6", "5", {"90", "a"}],
          route: route(id: "Green-E", line: "line-Green", type: :subway),
          direction_id: 0,
          displayed_headsign: "Green Line",
          location: :inside,
          mode: :gl
        )
      ]

      section = %NormalSection{
        rows: rows,
        layout: %Layout{},
        header: %Header{title: "Section Header"},
        grouping_type: :time
      }

      assert %{
               type: :normal_section,
               rows: [
                 %{headsign: %{headsigns: ["Medford/Tufts", "Medfd/Tufts"]}},
                 %{
                   route: %{color: :green, text: "GL", type: :text},
                   additional_text: %{
                     icon: nil,
                     text: [
                       %{format: "bold", text: "Shuttle buses"},
                       "from",
                       %{format: "bold", text: "Eastbound Stops"},
                       "to",
                       %{format: "bold", text: "Westbound Stops"},
                       "",
                       ""
                     ]
                   },
                   header_text: %{
                     icon: nil,
                     text: ["No Green Line service", %{special: :break}, "Use Shuttle Buses"]
                   },
                   icon: %{color: :green, effect: :shuttle},
                   id: "1YzFxpljhJdmoKO7KXJyVg==",
                   type: :alert_row
                 }
               ]
             } =
               Departures.serialize_section(section, pre_fare_screen, now, false)
    end

    test "serializes alert rows for station closed", %{
      pre_fare_screen: pre_fare_screen,
      now: now
    } do
      rows = [
        alert_row(
          alert_id: "alert_id",
          effect: :station_closure,
          header: "We have a station closure",
          active_period: [{~U[2026-01-01T11:00:00Z], nil}],
          informed_entity_ids: ["6", "5", {"90", "a"}],
          route: route(id: "Red", line: "line-Red", type: :subway),
          direction_id: nil,
          displayed_headsign: "Red Line",
          location: :inside,
          stop_name: "Stop Name",
          mode: :rl
        )
      ]

      section = %NormalSection{
        rows: rows,
        layout: %Layout{},
        header: %Header{title: "Section Header"},
        grouping_type: :time
      }

      assert %{
               type: :normal_section,
               rows: [
                 %{
                   additional_text: %{icon: nil, text: ["We have a station closure"]},
                   header_text: %{icon: nil, text: ["Trains skip Stop Name"]},
                   icon: %{color: :red, effect: :station_closure},
                   id: "1YzFxpljhJdmoKO7KXJyVg==",
                   route: %{color: :red, text: "RL", type: :text},
                   type: :alert_row
                 }
               ]
             } =
               Departures.serialize_section(section, pre_fare_screen, now, false)
    end

    test "serializes alert row for stop moved", %{
      pre_fare_screen: pre_fare_screen,
      now: now
    } do
      rows = [
        alert_row(
          alert_id: "alert_id",
          effect: :stop_moved,
          header: "We have a stop moved",
          active_period: [{~U[2026-01-01T11:00:00Z], nil}],
          informed_entity_ids: ["6", "5", {"90", "a"}],
          route: route(id: "109", line: "line-bus", type: :bus),
          direction_id: nil,
          displayed_headsign: "109",
          location: :inside,
          mode: :bus
        )
      ]

      section = %NormalSection{
        rows: rows,
        layout: %Layout{},
        header: %Header{title: "Section Header"},
        grouping_type: :time
      }

      assert %{
               type: :normal_section,
               rows: [
                 %{
                   additional_text: %{icon: nil, text: ["We have a stop moved"]},
                   header_text: %{icon: nil, text: ["Stop Moved"]},
                   icon: %{color: :yellow, effect: :stop_moved},
                   id: "1YzFxpljhJdmoKO7KXJyVg==",
                   route: %{color: :yellow, text: "109", type: :text},
                   type: :alert_row
                 }
               ]
             } =
               Departures.serialize_section(section, pre_fare_screen, now, false)
    end

    test "serializes normal section with first trip row", %{dup_screen: dup_screen, now: now} do
      rows = [
        special_trip_row(
          schedule_id: "one",
          departure_time: ~U[2020-01-01T00:01:10Z],
          route: route(id: "Green-E", type: :subway),
          headsign: "Medford/Tufts",
          direction_id: 1,
          stop_id: "stop_id",
          special_trip_type: :first_trip
        )
      ]

      section = %NormalSection{
        rows: rows,
        layout: %Layout{},
        header: %Header{title: "Section Header"},
        grouping_type: :time
      }

      assert %{
               rows: [
                 %{
                   headsign: %{headsigns: ["Medford/Tufts", "Medfd/Tufts"]},
                   is_first_trip: true,
                   route: %{type: :text, text: "GL·E", color: :green},
                   times_with_crowding: [
                     %{
                       id: "one",
                       time: %{type: :timestamp, minute: 1, hour: 7}
                     }
                   ],
                   type: :departure_row
                 }
               ]
             } =
               Departures.serialize_section(section, dup_screen, now, false)
    end

    test "serializes normal section with service ended row", %{dup_screen: dup_screen, now: now} do
      rows = [
        special_trip_row(
          schedule_id: "one",
          departure_time: ~U[2020-01-01T00:01:10Z],
          route: route(id: "Green-E", type: :subway),
          headsign: "Medford/Tufts",
          direction_id: 1,
          stop_id: "stop_id",
          special_trip_type: :service_ended
        )
      ]

      section = %NormalSection{
        rows: rows,
        layout: %Layout{},
        header: %Header{title: "Section Header"},
        grouping_type: :time
      }

      assert %{
               rows: [
                 %{
                   headsign: %{headsigns: ["Medford/Tufts", "Medfd/Tufts"]},
                   route: %{type: :text, text: "GL·E", color: :green},
                   times_with_crowding: [
                     %{
                       id: "one",
                       time: %{type: :overnight}
                     }
                   ],
                   type: :departure_row
                 }
               ]
             } =
               Departures.serialize_section(section, dup_screen, now, false)
    end

    test "does not group bus departures with the same pill, but different headsigns", %{
      bus_shelter_screen: bus_shelter_screen,
      now: now
    } do
      route = route(id: "57", type: :bus)
      time = ~U[2020-01-01T00:01:10Z]

      rows = [
        build_departure(nil, route, time, "Watertown Yard"),
        build_departure(nil, route, time, "Watertown Yard via Union Square Allston")
      ]

      section = bus_section(rows)

      assert %{
               type: :normal_section,
               rows: [
                 %{
                   headsign: %{headsigns: ["Watertown Yard"]},
                   route: %{color: :yellow, text: "57", type: :text}
                 },
                 %{
                   headsign: %{headsigns: ["Watertown Yard"]},
                   route: %{color: :yellow, text: "57", type: :text}
                 }
               ]
             } =
               Departures.serialize_section(section, bus_shelter_screen, now, false)
    end

    test "groups bus departures by pill and headsign",
         %{bus_shelter_screen: screen, now: now} do
      route_a = route(id: "15", type: :bus)
      route_b = route(id: "44", type: :bus)

      rows = [
        build_departure("a1", route_a, DateTime.add(now, 1, :minute)),
        build_departure("b1", route_b, DateTime.add(now, 1, :minute)),
        build_departure("b2", route_b, DateTime.add(now, 1, :minute)),
        build_departure("a2", route_a, DateTime.add(now, 3, :minute)),
        build_departure("a3", route_a, DateTime.add(now, 5, :minute), "Nubian"),
        build_departure("a4", route_a, DateTime.add(now, 6, :minute))
      ]

      section = bus_section(rows)

      assert %{
               rows: [
                 %{
                   route: %{color: :yellow, text: "15", type: :text},
                   headsign: %{headsigns: ["Ruggles"]},
                   times_with_crowding: [%{id: "a1"}, %{id: "a2"}, %{id: "a4"}]
                 },
                 %{
                   route: %{color: :yellow, text: "44", type: :text},
                   headsign: %{headsigns: ["Ruggles"]},
                   times_with_crowding: [%{id: "b1"}, %{id: "b2"}]
                 },
                 %{
                   route: %{text: "15"},
                   headsign: %{headsigns: ["Nubian"]},
                   times_with_crowding: [%{id: "a3"}]
                 }
               ]
             } = Departures.serialize_section(section, screen, now)
    end

    test "does not group bus departures for DUPs", %{dup_screen: screen, now: now} do
      route = route(id: "15", type: :bus)

      rows = [
        build_departure("a1", route, DateTime.add(now, 1, :minute)),
        build_departure("a2", route, DateTime.add(now, 2, :minute))
      ]

      assert %{
               mode: :bus,
               rows: [
                 %{times_with_crowding: [%{id: "a1"}]},
                 %{times_with_crowding: [%{id: "a2"}]}
               ]
             } = Departures.serialize_section(bus_section(rows), screen, now)
    end

    test "does not group bus destinations for DUPs", %{dup_screen: screen, now: now} do
      route = route(id: "15", type: :bus)

      rows = [
        build_departure("a1", route, DateTime.add(now, 1, :minute), "Nubian"),
        build_departure("a2", route, DateTime.add(now, 2, :minute), "Nubian")
      ]

      assert %{
               rows: [
                 %{times_with_crowding: [%{id: "a1"}]},
                 %{times_with_crowding: [%{id: "a2"}]}
               ]
             } = Departures.serialize_section(bus_section(rows, :destination), screen, now)
    end

    test "keeps subway, light rail, and CR departures separate on DUPs", %{
      dup_screen: screen,
      now: now
    } do
      for {mode, route_id, route_type} <- [
            {:rl, "Red", :subway},
            {:gl, "Green-D", :light_rail},
            {:cr, "CR-Providence", :rail}
          ] do
        route = route(id: route_id, type: route_type)

        rows = [
          build_departure("first", route, DateTime.add(now, 1, :minute), "Destination"),
          build_departure("second", route, DateTime.add(now, 2, :minute), "Destination")
        ]

        section = %NormalSection{
          rows: rows,
          layout: %Layout{},
          header: %Header{title: "Section Header"},
          grouping_type: :time,
          mode: mode
        }

        assert %{
                 rows: [
                   %{times_with_crowding: [%{id: "first"}]},
                   %{times_with_crowding: [%{id: "second"}]}
                 ]
               } = Departures.serialize_section(section, screen, now)
      end
    end

    test "limits bus destinations after grouping rather than individual departures", %{
      bus_shelter_screen: screen,
      now: now
    } do
      back_bay = route(id: "39", type: :bus)
      city_point = route(id: "9", type: :bus)

      max_rows_per_section = Departures.max_rows_per_section()

      repeated_departures =
        for minute <- 1..max_rows_per_section do
          build_departure(
            "39-#{minute}",
            back_bay,
            DateTime.add(now, minute, :minute),
            "Back Bay"
          )
        end

      rows =
        repeated_departures ++
          [build_departure("9-10", city_point, DateTime.add(now, 10, :minute), "City Point")]

      assert %{
               rows: [
                 %{route: %{text: "39"}, times_with_crowding: back_bay_times},
                 %{route: %{text: "9"}, times_with_crowding: [%{id: "9-10"}]}
               ]
             } = Departures.serialize_section(bus_section(rows, :destination), screen, now)

      assert max_rows_per_section >= 1
      assert length(back_bay_times) == max_rows_per_section
    end

    test "limits bus sections to @max_rows_per_section grouped rows", %{
      bus_shelter_screen: screen,
      now: now
    } do
      max_rows_per_section = Departures.max_rows_per_section()

      rows =
        for minute <- 1..(max_rows_per_section + 1) do
          build_departure(
            "departure-#{minute}",
            route(id: "#{minute}", type: :bus),
            DateTime.add(now, minute, :minute)
          )
        end
        |> Enum.reverse()

      assert %{rows: serialized_rows} =
               Departures.serialize_section(bus_section(rows), screen, now)

      assert max_rows_per_section >= 1
      assert length(serialized_rows) == max_rows_per_section
      refute Enum.any?(serialized_rows, &(&1.route.text == "16"))
    end

    test "sorts and groups bus departures by first departure time",
         %{bus_shelter_screen: screen, now: now} do
      bus_22 = route(id: "22", type: :bus)
      bus_29 = route(id: "29", type: :bus)
      bus_44 = route(id: "44", type: :bus)
      jackson_via = "Jackson Sq via Franklin Field"

      # IDs take the form of ROUTE-DEPARTURE_TIME, where the initial list is not sorted
      rows = [
        build_departure("22-31", bus_22, DateTime.add(now, 31, :minute)),
        build_departure("29-10", bus_29, DateTime.add(now, 10, :minute), jackson_via),
        build_departure("22-2", bus_22, DateTime.add(now, 2, :minute)),
        build_departure("44-21", bus_44, DateTime.add(now, 21, :minute), "Jackson Sq"),
        build_departure("29-28", bus_29, DateTime.add(now, 28, :minute), jackson_via),
        build_departure("22-28", bus_22, DateTime.add(now, 28 * 60 + 10))
      ]

      assert %{
               mode: :bus,
               rows: [
                 %{
                   route: %{text: "22"},
                   times_with_crowding: [
                     %{id: "22-2", time: %{minutes: 2}},
                     %{id: "22-28", time: %{minutes: 28}},
                     %{id: "22-31", time: %{minutes: 31}}
                   ]
                 },
                 %{
                   route: %{text: "29"},
                   times_with_crowding: [
                     %{id: "29-10", time: %{minutes: 10}},
                     %{id: "29-28", time: %{minutes: 28}}
                   ]
                 },
                 %{
                   route: %{text: "44"},
                   times_with_crowding: [%{id: "44-21", time: %{minutes: 21}}]
                 }
               ]
             } = Departures.serialize_section(bus_section(rows), screen, now)
    end

    test "orders bus countdowns and absolute times chronologically within and across groups", %{
      bus_shelter_screen: screen,
      now: now
    } do
      bus_15 = route(id: "15", type: :bus)
      bus_44 = route(id: "44", type: :bus)
      bus_45 = route(id: "45", type: :bus)
      trip = %Trip{headsign: "Ruggles", direction_id: 1}

      scheduled = fn id, route, minutes ->
        %Departure{
          schedule: %Schedule{
            id: id,
            departure_time: DateTime.add(now, minutes, :minute),
            route: route,
            trip: trip,
            stop: %Stop{}
          }
        }
      end

      rows = [
        scheduled.("scheduled-15", bus_15, 1),
        scheduled.("scheduled-44", bus_44, 2),
        build_departure("countdown-15", bus_15, DateTime.add(now, 300)),
        build_departure("now-15", bus_15, DateTime.add(now, 15)),
        build_departure("countdown-45", bus_45, DateTime.add(now, 180)),
        build_departure("later-15", bus_15, DateTime.add(now, 3600))
      ]

      section = bus_section(rows)

      assert %{
               type: :normal_section,
               rows: [
                 %{
                   route: %{text: "15"},
                   times_with_crowding: [
                     %{id: "now-15", time: %{type: :text}},
                     %{id: "scheduled-15", time: %{type: :timestamp}},
                     %{id: "countdown-15", time: %{type: :minutes}},
                     %{id: "later-15", time: %{type: :minutes}}
                   ]
                 },
                 %{
                   route: %{text: "44"},
                   times_with_crowding: [%{id: "scheduled-44", time: %{type: :timestamp}}]
                 },
                 %{
                   route: %{text: "45"},
                   times_with_crowding: [%{id: "countdown-45", time: %{type: :minutes}}]
                 }
               ]
             } = Departures.serialize_section(section, screen, now)
    end

    test "sorts bus departures around matching headway and special trip rows",
         %{bus_shelter_screen: screen, now: now} do
      bus_15 = route(id: "15", type: :bus)
      bus_44 = route(id: "44", type: :bus)

      headway = headway_row(route: bus_15, direction_id: 1, displayed_headsign: "Ruggles")

      first_trip =
        special_trip_row(
          schedule_id: "first",
          departure_time: DateTime.add(now, 7, :minute),
          route: bus_15,
          headsign: "Ruggles",
          direction_id: 1,
          special_trip_type: :first_trip
        )

      service_ended =
        special_trip_row(
          schedule_id: "ended",
          departure_time: now,
          route: bus_15,
          headsign: "Ruggles",
          direction_id: 1,
          special_trip_type: :service_ended
        )

      alert =
        alert_row(
          alert_id: "alert",
          effect: :stop_moved,
          header: "Stop moved",
          active_period: [{now, nil}],
          informed_entity_ids: ["stop"],
          route: bus_15,
          direction_id: 1,
          displayed_headsign: "Ruggles",
          mode: :bus,
          stop_id: "stop",
          stop_name: "Test Stop"
        )

      section =
        bus_section([
          build_departure("a1", bus_15, DateTime.add(now, 1, :minute)),
          build_departure("b1", bus_44, DateTime.add(now, 2, :minute)),
          build_departure("a2", bus_15, DateTime.add(now, 2, :minute)),
          headway,
          build_departure("a3", bus_15, DateTime.add(now, 3, :minute)),
          build_departure("a4", bus_15, DateTime.add(now, 4, :minute)),
          first_trip,
          build_departure("a5", bus_15, DateTime.add(now, 5, :minute)),
          service_ended,
          build_departure("a6", bus_15, DateTime.add(now, 6, :minute)),
          alert
        ])

      assert %{
               type: :normal_section,
               rows: [
                 %{type: :alert_row},
                 %{
                   route: %{text: "15"},
                   headsign: %{headsigns: ["Ruggles"]},
                   times_with_crowding: [
                     %{id: "a1"},
                     %{id: "a2"},
                     %{id: "a3"},
                     %{id: "a4"},
                     %{id: "a5"},
                     %{id: "a6"}
                   ]
                 },
                 %{route: %{text: "44"}, times_with_crowding: [%{id: "b1"}]},
                 %{is_first_trip: true, times_with_crowding: [%{id: "first"}]},
                 %{times_with_crowding: [%{id: "ended", time: %{type: :overnight}}]},
                 %{times_with_crowding: [%{time: %{type: :headway}}]}
               ]
             } = Departures.serialize_section(section, screen, now)
    end

    test "orders alert rows before departures and untimed rows after",
         %{bus_shelter_screen: screen, now: now} do
      route = route(id: "15", type: :bus)

      service_ended =
        special_trip_row(
          schedule_id: "ended",
          departure_time: now,
          route: route,
          headsign: "Ruggles",
          direction_id: 1,
          special_trip_type: :service_ended
        )

      headway =
        headway_row(route: route, direction_id: 1, displayed_headsign: "Ruggles")

      notice = %FreeTextLine{icon: nil, text: ["Notice"]}

      alert =
        alert_row(
          alert_id: "alert",
          effect: :stop_moved,
          header: "Stop moved",
          active_period: [{now, nil}],
          informed_entity_ids: ["stop"],
          route: route,
          direction_id: 1,
          displayed_headsign: "Ruggles",
          mode: :bus,
          stop_id: "stop",
          stop_name: "Test Stop"
        )

      section =
        bus_section([
          notice,
          headway,
          service_ended,
          alert,
          build_departure("a1", route, DateTime.add(now, 1, :minute))
        ])

      assert %{
               rows: [
                 %{type: :alert_row},
                 %{times_with_crowding: [%{id: "a1"}]},
                 %{times_with_crowding: [%{time: %{type: :overnight}}]},
                 %{times_with_crowding: [%{time: %{type: :headway}}]},
                 %{type: :notice_row}
               ]
             } = Departures.serialize_section(section, screen, now)
    end

    test "serializes an empty CR normal section", %{
      bus_shelter_screen: screen,
      now: now
    } do
      assert %{
               type: :normal_section,
               rows: [],
               layout: %{min: 1, include_later: false}
             } = Departures.serialize_section(cr_section([]), screen, now, false)
    end

    test "serializes a CR section with only one direction without adding an empty subsection", %{
      bus_shelter_screen: screen,
      now: now
    } do
      route = route(id: "CR-Providence", type: :rail)

      rows = [
        %Departure{
          prediction: %Prediction{
            id: "inbound",
            departure_time: DateTime.add(now, 5, :minute),
            route: route,
            trip: %Trip{headsign: "South Station", direction_id: 1},
            stop: %Stop{}
          }
        }
      ]

      assert %{
               type: :normal_section,
               rows: [
                 %{
                   direction_id: 1,
                   headsign: %{headsigns: ["South Station", "South Sta"]},
                   times_with_crowding: [
                     %{
                       id: "inbound",
                       time: %{type: :timestamp, hour: 7, minute: 5}
                     }
                   ]
                 }
               ]
             } = Departures.serialize_section(cr_section(rows), screen, now, false)
    end

    test "preserves the input order of mixed-direction CR departures", %{
      bus_shelter_screen: screen,
      now: now
    } do
      route = route(id: "CR-Providence", type: :rail)

      rows = [
        cr_departure("outbound", route, DateTime.add(now, 10, :minute), "Providence", 0),
        cr_departure("inbound", route, DateTime.add(now, 5, :minute), "South Station", 1)
      ]

      assert %{
               rows: [
                 %{
                   direction_id: 0,
                   headsign: %{headsigns: ["Providence"]},
                   times_with_crowding: [
                     %{
                       id: "outbound",
                       time: %{type: :timestamp, hour: 7, minute: 10}
                     }
                   ]
                 },
                 %{
                   direction_id: 1,
                   headsign: %{headsigns: ["South Station", "South Sta"]},
                   times_with_crowding: [
                     %{
                       id: "inbound",
                       time: %{type: :timestamp, hour: 7, minute: 5}
                     }
                   ]
                 }
               ]
             } = Departures.serialize_section(cr_section(rows), screen, now, false)
    end

    test "groups consecutive CR departures by route and headsign within a direction", %{
      bus_shelter_screen: screen,
      now: now
    } do
      route = route(id: "CR-Providence", type: :rail)

      rows = [
        %Departure{
          prediction: %Prediction{
            id: "first",
            departure_time: DateTime.add(now, 5, :minute),
            route: route,
            trip: %Trip{headsign: "South Station", direction_id: 1},
            stop: %Stop{}
          }
        },
        %Departure{
          prediction: %Prediction{
            id: "second",
            departure_time: DateTime.add(now, 25, :minute),
            route: route,
            trip: %Trip{headsign: "South Station", direction_id: 1},
            stop: %Stop{}
          }
        }
      ]

      assert %{
               type: :normal_section,
               rows: [
                 %{
                   direction_id: 1,
                   route: %{type: :icon, icon: :rail, color: :purple, route_abbrev: "PVD"},
                   headsign: %{headsigns: ["South Station", "South Sta"]},
                   times_with_crowding: [
                     %{
                       id: "first",
                       time: %{type: :timestamp, hour: 7, minute: 5}
                     },
                     %{
                       id: "second",
                       time: %{type: :timestamp, hour: 7, minute: 25}
                     }
                   ]
                 }
               ]
             } = Departures.serialize_section(cr_section(rows), screen, now, false)
    end

    test "does not group CR departures across an intervening headsign", %{
      bus_shelter_screen: screen,
      now: now
    } do
      route = route(id: "CR-Providence", type: :rail)

      rows = [
        cr_departure("inbound-first", route, DateTime.add(now, 5, :minute)),
        cr_departure("outbound", route, DateTime.add(now, 8, :minute), "Providence", 0),
        cr_departure("inbound-second", route, DateTime.add(now, 25, :minute))
      ]

      assert %{
               rows: [
                 %{
                   direction_id: 1,
                   headsign: %{headsigns: ["South Station", "South Sta"]},
                   times_with_crowding: [
                     %{
                       id: "inbound-first",
                       time: %{type: :timestamp, hour: 7, minute: 5}
                     }
                   ]
                 },
                 %{
                   direction_id: 0,
                   headsign: %{headsigns: ["Providence"]},
                   times_with_crowding: [
                     %{
                       id: "outbound",
                       time: %{type: :timestamp, hour: 7, minute: 8}
                     }
                   ]
                 },
                 %{
                   direction_id: 1,
                   headsign: %{headsigns: ["South Station", "South Sta"]},
                   times_with_crowding: [
                     %{
                       id: "inbound-second",
                       time: %{type: :timestamp, hour: 7, minute: 25}
                     }
                   ]
                 }
               ]
             } = Departures.serialize_section(cr_section(rows), screen, now, false)
    end

    test "groups consecutive CR departures with matching route and headsign across directions",
         %{bus_shelter_screen: screen, now: now} do
      rail = route(id: "CR-Providence", type: :rail)

      rows = [
        cr_departure("outbound", rail, DateTime.add(now, 5, :minute), "South Station", 0),
        cr_departure("inbound", rail, DateTime.add(now, 10, :minute), "South Station", 1)
      ]

      assert %{
               rows: [
                 %{
                   direction_id: 0,
                   times_with_crowding: [%{id: "outbound"}, %{id: "inbound"}]
                 }
               ]
             } = Departures.serialize_section(cr_section(rows), screen, now)
    end

    test "keeps CR departures separate across matching special and alert rows", %{
      bus_shelter_screen: screen,
      now: now
    } do
      rail = route(id: "CR-Providence", type: :rail)

      separators = [
        headway_row(route: rail, direction_id: 1, displayed_headsign: "South Station"),
        special_trip_row(
          schedule_id: "first",
          departure_time: DateTime.add(now, 7, :minute),
          route: rail,
          headsign: "South Station",
          direction_id: 1,
          special_trip_type: :first_trip
        ),
        special_trip_row(
          schedule_id: "ended",
          departure_time: now,
          route: rail,
          headsign: "South Station",
          direction_id: 1,
          special_trip_type: :service_ended
        ),
        alert_row(
          alert_id: "alert",
          effect: :station_closure,
          header: "Station closed",
          active_period: [{now, nil}],
          informed_entity_ids: ["stop"],
          route: rail,
          direction_id: 1,
          displayed_headsign: "South Station",
          stop_name: "Test Station",
          mode: :cr
        )
      ]

      for separator <- separators do
        rows = [
          cr_departure("first", rail, DateTime.add(now, 5, :minute)),
          separator,
          cr_departure("second", rail, DateTime.add(now, 10, :minute))
        ]

        assert %{
                 rows: [
                   %{times_with_crowding: [%{id: "first"}]},
                   _separator,
                   %{times_with_crowding: [%{id: "second"}]}
                 ]
               } = Departures.serialize_section(cr_section(rows), screen, now)
      end
    end

    test "keeps consecutive CR departures with different routes separate", %{
      bus_shelter_screen: screen,
      now: now
    } do
      providence = route(id: "CR-Providence", type: :rail)
      franklin = route(id: "CR-Franklin", type: :rail)

      rows = [
        cr_departure("pvd", providence, DateTime.add(now, 5, :minute)),
        cr_departure("franklin", franklin, DateTime.add(now, 10, :minute))
      ]

      assert %{
               rows: [
                 %{
                   route: %{type: :icon, icon: :rail, color: :purple, route_abbrev: "PVD"},
                   times_with_crowding: [
                     %{id: "pvd", time: %{type: :timestamp, hour: 7, minute: 5}}
                   ]
                 },
                 %{
                   route: %{type: :icon, icon: :rail, color: :purple, route_abbrev: "FRK"},
                   times_with_crowding: [
                     %{id: "franklin", time: %{type: :timestamp, hour: 7, minute: 10}}
                   ]
                 }
               ]
             } = Departures.serialize_section(cr_section(rows), screen, now)
    end

    test "limits CR normal sections to the maximum row count", %{
      bus_shelter_screen: screen,
      now: now
    } do
      route = route(id: "CR-Providence", type: :rail)
      max_rows = Departures.max_rows_per_section()

      rows =
        for minute <- 1..(max_rows + 1) do
          cr_departure("cr-#{minute}", route, DateTime.add(now, minute, :minute))
        end

      assert %{rows: [%{times_with_crowding: times}]} =
               Departures.serialize_section(cr_section(rows), screen, now, false)

      assert Enum.map(times, & &1.id) == for(minute <- 1..max_rows, do: "cr-#{minute}")
    end

    test "applies the CR row limit before considering directions", %{
      dup_screen: screen,
      now: now
    } do
      rail = route(id: "CR-Providence", type: :rail)
      max_rows = Departures.max_rows_per_section()

      outbound =
        for minute <- 1..max_rows do
          cr_departure(
            "outbound-#{minute}",
            rail,
            DateTime.add(now, minute, :minute),
            "Providence",
            0
          )
        end

      inbound = cr_departure("inbound", rail, DateTime.add(now, 30, :minute))

      assert %{rows: rows} =
               Departures.serialize_section(cr_section(outbound ++ [inbound]), screen, now)

      expected =
        for minute <- 1..max_rows do
          {0, "outbound-#{minute}", %{type: :timestamp, hour: 7, minute: minute}}
        end

      assert Enum.map(rows, fn %{
                                 direction_id: direction,
                                 times_with_crowding: [%{id: id, time: time}]
                               } ->
               {direction, id, time}
             end) == expected
    end

    test "serializes CR track numbers as text pills", %{
      bus_shelter_screen: screen,
      now: now
    } do
      route = route(id: "CR-Providence", type: :rail)

      departure =
        cr_departure("tracked", route, DateTime.add(now, 5, :minute))
        |> put_in([Access.key(:prediction), Access.key(:track_number)], 7)

      assert %{
               rows: [
                 %{
                   route: %{
                     type: :text,
                     text: "TR7",
                     color: :purple,
                     route_abbrev: "PVD"
                   },
                   times_with_crowding: [
                     %{
                       id: "tracked",
                       time: %{type: :timestamp, hour: 7, minute: 5}
                     }
                   ]
                 }
               ]
             } = Departures.serialize_section(cr_section([departure]), screen, now, false)
    end

    test "serializes live and scheduled CR departure times", %{
      bus_shelter_screen: screen,
      now: now
    } do
      route = route(id: "CR-Providence", type: :rail)

      prediction =
        cr_departure("live", route, DateTime.add(now, 5, :minute))

      schedule = %Departure{
        schedule: %Schedule{
          id: "scheduled",
          departure_time: DateTime.add(now, 25, :minute),
          route: route,
          trip: %Trip{headsign: "Providence", direction_id: 0},
          stop: %Stop{}
        }
      }

      assert %{
               rows: [
                 %{
                   times_with_crowding: [
                     %{
                       id: "live",
                       time: %{type: :timestamp, hour: 7, minute: 5},
                       is_live: true
                     }
                   ]
                 },
                 %{
                   times_with_crowding: [
                     %{
                       id: "scheduled",
                       time: %{type: :timestamp, hour: 7, minute: 25},
                       is_live: false
                     }
                   ]
                 }
               ]
             } =
               Departures.serialize_section(
                 cr_section([prediction, schedule]),
                 screen,
                 now,
                 false
               )
    end

    test "serializes CR headway rows on shelter screens", %{
      bus_shelter_screen: shelter,
      now: now
    } do
      rail = route(id: "CR-Providence", type: :rail)

      row =
        headway_row(
          route: rail,
          direction_id: 1,
          displayed_headsign: "South Station",
          range: {20, 30}
        )

      assert %{
               rows: [
                 %{
                   id: id,
                   direction_id: 1,
                   route: %{type: :icon, icon: :rail, color: :purple, route_abbrev: "PVD"},
                   headsign: %{headsigns: ["South Station", "South Sta"]},
                   times_with_crowding: [
                     %{id: id, time: %{type: :headway, range: %{lo: 20, hi: 30}}}
                   ]
                 }
               ]
             } = Departures.serialize_section(cr_section([row]), shelter, now)
    end

    test "serializes CR headway rows on DUP screens", %{dup_screen: dup, now: now} do
      rail = route(id: "CR-Providence", type: :rail)

      row =
        headway_row(
          route: rail,
          direction_id: 1,
          displayed_headsign: "South Station",
          range: {20, 30}
        )

      assert %{
               rows: [
                 %{
                   id: dup_id,
                   direction_id: 1,
                   headsign: %{headsigns: ["South Station"]},
                   times_with_crowding: [
                     %{id: dup_id, time: %{type: :status, pages: ["every 20-30m"]}}
                   ]
                 }
               ]
             } = Departures.serialize_section(cr_section([row]), dup, now)
    end

    test "serializes route pills and station-closure icons for CR alerts", %{
      pre_fare_screen: screen,
      now: now
    } do
      providence = route(id: "CR-Providence", type: :rail)
      franklin = route(id: "CR-Franklin", type: :rail)

      alert =
        alert_row(
          alert_id: "cr-alert",
          effect: :station_closure,
          header: "Station closed",
          active_period: [{now, nil}],
          informed_entity_ids: ["stop"],
          route: providence,
          direction_id: 1,
          displayed_headsign: "South Station",
          stop_name: "Test Station",
          mode: :cr
        )

      assert %{
               rows: [
                 %{
                   type: :alert_row,
                   route: %{type: :icon, icon: :rail, color: :purple, route_abbrev: "PVD"},
                   icon: %{color: :purple, effect: :station_closure}
                 },
                 %{
                   type: :alert_row,
                   route: %{type: :icon, icon: :rail, color: :purple},
                   icon: %{color: :purple, effect: :station_closure}
                 }
               ]
             } =
               Departures.serialize_section(
                 cr_section([alert, %{alert | routes: [providence, franklin]}]),
                 screen,
                 now
               )
    end

    test "serializes CR first-trip and service-ended rows", %{
      bus_shelter_screen: screen,
      now: now
    } do
      rail = route(id: "CR-Providence", type: :rail)

      rows =
        for {id, type} <- [{"first", :first_trip}, {"ended", :service_ended}] do
          special_trip_row(
            schedule_id: id,
            departure_time: DateTime.add(now, 5, :minute),
            route: rail,
            headsign: "South Station",
            direction_id: 1,
            special_trip_type: type
          )
        end

      assert %{
               rows: [
                 %{
                   direction_id: 1,
                   is_first_trip: true,
                   route: %{type: :icon, icon: :rail, color: :purple, route_abbrev: "PVD"},
                   times_with_crowding: [
                     %{id: "first", time: %{type: :timestamp, hour: 7, minute: 5}}
                   ]
                 },
                 %{
                   direction_id: 1,
                   is_first_trip: false,
                   route: %{type: :icon, icon: :rail, color: :purple, route_abbrev: "PVD"},
                   times_with_crowding: [
                     %{id: "ended", time: %{type: :overnight, with_text: true, is_live: false}}
                   ]
                 }
               ]
             } = Departures.serialize_section(cr_section(rows), screen, now)
    end
  end

  describe "group_consecutive_departures/3" do
    setup do
      %{
        bus_shelter_screen: %Screen{
          app_id: :bus_shelter_v2,
          vendor: :lg_mri,
          device_id: "TEST",
          name: "TEST",
          app_params: nil
        },
        dup_screen: %Screen{
          app_id: :dup_v2,
          vendor: :outfront,
          device_id: "TEST",
          name: "TEST",
          app_params: nil
        }
      }
    end

    test "groups consecutive departures with matching routes and headsigns", %{
      bus_shelter_screen: bus_shelter_screen
    } do
      d1 = %Departure{
        prediction: %Prediction{route: %Route{id: "1"}, trip: %Trip{headsign: "Nubian"}}
      }

      d2 = %Departure{
        prediction: %Prediction{route: %Route{id: "1"}, trip: %Trip{headsign: "Nubian"}}
      }

      d3 = %Departure{
        schedule: %Schedule{route: %Route{id: "22"}, trip: %Trip{headsign: "Ruggles"}}
      }

      d4 = %Departure{
        prediction: %Prediction{route: %Route{id: "28"}, trip: %Trip{headsign: "Ruggles"}}
      }

      d5 = %Departure{
        prediction: %Prediction{route: %Route{id: "22"}, trip: %Trip{headsign: "Ruggles"}}
      }

      d6 = %Departure{
        schedule: %Schedule{
          route: %Route{id: "22"},
          trip: %Trip{headsign: "Ruggles via Somewhere"}
        }
      }

      d7 = %Departure{
        prediction: %Prediction{
          route: %Route{id: "22"},
          trip: %Trip{headsign: "Ruggles via Somewhere"}
        }
      }

      departures = [d1, d2, d3, d4, d5, d6, d7]
      expected = [[d1, d2], [d3], [d4], [d5], [d6, d7]]

      assert expected ==
               Departures.group_consecutive_departures(departures, bus_shelter_screen)
    end

    test "groups departures and ignores notices", %{bus_shelter_screen: bus_shelter_screen} do
      d1 = %Departure{
        prediction: %Prediction{route: %Route{id: "1"}, trip: %Trip{headsign: "Nubian"}}
      }

      d2 = %Departure{
        prediction: %Prediction{route: %Route{id: "1"}, trip: %Trip{headsign: "Nubian"}}
      }

      d3 = %Departure{
        schedule: %Schedule{route: %Route{id: "22"}, trip: %Trip{headsign: "Ruggles"}}
      }

      n1 = %FreeTextLine{icon: nil, text: []}

      departures = [d1, d2, d3, n1]
      expected = [[d1, d2], [d3], [n1]]

      assert expected ==
               Departures.group_consecutive_departures(departures, bus_shelter_screen)
    end

    test "keeps departures ungrouped for DUPs for ferry", %{dup_screen: dup_screen} do
      d1 = %Departure{
        prediction: %Prediction{route: %Route{id: "r1"}, trip: %Trip{headsign: "Dock1"}}
      }

      d2 = %Departure{
        prediction: %Prediction{route: %Route{id: "r1"}, trip: %Trip{headsign: "Dock1"}}
      }

      d3 = %Departure{
        schedule: %Schedule{route: %Route{id: "r2"}, trip: %Trip{headsign: "Dock2"}}
      }

      d4 = %Departure{
        schedule: %Schedule{route: %Route{id: "r2"}, trip: %Trip{headsign: "Dock2"}}
      }

      departures = [d1, d2, d3, d4]
      expected = [[d1], [d2], [d3], [d4]]
      assert expected == Departures.group_consecutive_departures(departures, dup_screen)
    end

    test "never groups headways or special trips with matching departures or each other", %{
      bus_shelter_screen: screen
    } do
      route = route(id: "Green-D", type: :light_rail)
      trip = %Trip{headsign: "Riverside", direction_id: 0}
      departure = %Departure{prediction: %Prediction{route: route, trip: trip}}
      headway = {route, 0, {7, 12}, "Riverside"}
      first_trip = {%Schedule{route: route, trip: trip}, :first_trip}
      service_ended = {%Schedule{route: route, trip: trip}, :service_ended}
      rows = [departure, departure, headway, headway, first_trip, service_ended, departure]

      assert Departures.group_consecutive_departures(rows, screen) == [
               [departure, departure],
               [headway],
               [headway],
               [first_trip],
               [service_ended],
               [departure]
             ]
    end
  end

  describe "serialize_route/3" do
    setup do
      %{
        serializer: &RoutePill.serialize_for_departure/4,
        pre_fare_screen: struct(Screen, %{app_id: :pre_fare_v2})
      }
    end

    test "handles default", %{serializer: serializer, pre_fare_screen: screen} do
      departure = %Departure{
        prediction: %Prediction{
          route: route(id: "Blue", name: "Blue Line", type: :subway)
        }
      }

      assert %{type: :text, text: "BL", color: :blue} ==
               Departures.serialize_route([departure], serializer, screen)

      departure = %Departure{
        prediction: %Prediction{
          route: route(id: "Green-B", name: "Green Line B", type: :subway)
        }
      }

      assert %{type: :text, text: "GL·B", color: :green} ==
               Departures.serialize_route([departure], serializer, screen)

      departure = %Departure{
        prediction: %Prediction{route: route(id: "741", name: "SL1", type: :bus)}
      }

      assert %{type: :text, text: "SL1", color: :silver} ==
               Departures.serialize_route([departure], serializer, screen)

      departure = %Departure{
        prediction: %Prediction{route: route(id: "1", name: "1", type: :bus)}
      }

      assert %{type: :text, text: "1", color: :yellow} ==
               Departures.serialize_route([departure], serializer, screen)
    end

    test "handles slashed routes", %{serializer: serializer, pre_fare_screen: screen} do
      departure = %Departure{
        prediction: %Prediction{route: route(id: "214216", name: "214/216", type: :bus)}
      }

      assert %{type: :slashed, part1: "214", part2: "216", color: :yellow} ==
               Departures.serialize_route([departure], serializer, screen)
    end

    test "handles rail", %{serializer: serializer, pre_fare_screen: screen} do
      departure = %Departure{
        prediction: %Prediction{route: route(id: "CR-Providence", type: :rail)}
      }

      assert %{type: :icon, icon: :rail, color: :purple, route_abbrev: "PVD"} ==
               Departures.serialize_route([departure], serializer, screen)
    end

    test "handles ferry", %{serializer: serializer, pre_fare_screen: screen} do
      departure = %Departure{
        prediction: %Prediction{route: route(id: "Boat-F1", type: :ferry)}
      }

      assert %{type: :icon, icon: :boat, color: :teal} ==
               Departures.serialize_route([departure], serializer, screen)
    end

    test "handles track numbers", %{serializer: serializer, pre_fare_screen: screen} do
      departure = %Departure{
        prediction: %Prediction{route: route(id: "CR-Providence", type: :rail), track_number: 7}
      }

      assert %{type: :text, text: "TR7", color: :purple, route_abbrev: "PVD"} ==
               Departures.serialize_route([departure], serializer, screen)
    end
  end

  describe "group_by_unique_destination/1" do
    test "groups by unique destinations on headsign and direction_id" do
      d1 = %Departure{
        schedule: %Schedule{
          route: %Route{id: "22"},
          trip: %Trip{headsign: "Government Center", direction_id: 1}
        }
      }

      d2 = %Departure{
        prediction: %Prediction{
          route: %Route{id: "28"},
          trip: %Trip{headsign: "Medford/Tufts", direction_id: 1}
        }
      }

      d3 = %Departure{
        prediction: %Prediction{
          route: %Route{id: "22"},
          trip: %Trip{headsign: "Government Center", direction_id: 1}
        }
      }

      d4 = %Departure{
        prediction: %Prediction{
          route: %Route{id: "1"},
          trip: %Trip{headsign: "Cleveland Circle", direction_id: 0}
        }
      }

      d5 = %Departure{
        schedule: %Schedule{
          route: %Route{id: "22"},
          trip: %Trip{headsign: "Riverside", direction_id: 0}
        }
      }

      d6 = %Departure{
        prediction: %Prediction{
          route: %Route{id: "1"},
          trip: %Trip{headsign: "Cleveland Circle", direction_id: 0}
        }
      }

      d7 = %Departure{
        prediction: %Prediction{
          route: %Route{id: "22"},
          trip: %Trip{headsign: "Riverside", direction_id: 0}
        }
      }

      departures = [d1, d2, d3, d4, d5, d6, d7]
      expected = [[d1], [d2], [d4], [d5]]
      assert expected == Departures.group_by_unique_destination(departures)
    end
  end

  describe "serialize_headsign/2" do
    setup do
      %{
        bus_shelter_screen: %Screen{
          app_id: :bus_shelter_v2,
          vendor: :lg_mri,
          device_id: "TEST",
          name: "TEST",
          app_params: nil
        },
        dup_screen: %Screen{
          app_id: :dup_v2,
          vendor: :outfront,
          device_id: "TEST",
          name: "TEST",
          app_params: nil
        },
        gl_eink_screen: %Screen{
          app_id: :gl_eink_v2,
          vendor: :gds,
          device_id: "TEST",
          name: "TEST",
          app_params: nil
        }
      }
    end

    test "handles default", %{bus_shelter_screen: bus_shelter_screen} do
      departure = %Departure{prediction: %Prediction{trip: %Trip{headsign: "Ruggles"}}}

      assert %{headsigns: ["Ruggles"], variation: nil} ==
               Departures.serialize_headsign([departure], bus_shelter_screen)
    end

    test "handles default on einks", %{gl_eink_screen: gl_eink_screen} do
      departure = %Departure{prediction: %Prediction{trip: %Trip{headsign: "Ruggles"}}}

      assert %{headsign: "Ruggles", headsigns: ["Ruggles"], variation: nil} ==
               Departures.serialize_headsign([departure], gl_eink_screen)
    end

    test "handles via variations", %{
      bus_shelter_screen: bus_shelter_screen,
      gl_eink_screen: gl_eink_screen
    } do
      departure = %Departure{prediction: %Prediction{trip: %Trip{headsign: "Nubian via Allston"}}}

      assert %{headsigns: ["Nubian"], variation: "via Allston"} ==
               Departures.serialize_headsign([departure], bus_shelter_screen)

      assert %{headsign: "Nubian", headsigns: ["Nubian"], variation: "via Allston"} ==
               Departures.serialize_headsign([departure], gl_eink_screen)
    end

    test "does not handle via on DUPs", %{dup_screen: dup_screen} do
      departure = %Departure{prediction: %Prediction{trip: %Trip{headsign: "Nubian via Allston"}}}

      assert %{headsigns: ["Nubian via Allston", "Nubian v/ Allston"], variation: nil} ==
               Departures.serialize_headsign([departure], dup_screen)
    end

    test "handles parenthesized variations", %{
      bus_shelter_screen: bus_shelter_screen,
      gl_eink_screen: gl_eink_screen
    } do
      departure = %Departure{
        prediction: %Prediction{trip: %Trip{headsign: "Beth Israel (Limited Stops)"}}
      }

      assert %{headsigns: ["Beth Israel"], variation: "(Limited Stops)"} ==
               Departures.serialize_headsign([departure], bus_shelter_screen)

      assert %{headsign: "Beth Israel", headsigns: ["Beth Israel"], variation: "(Limited Stops)"} ==
               Departures.serialize_headsign([departure], gl_eink_screen)
    end

    test "shortens shuttle headsigns", %{
      bus_shelter_screen: bus_shelter_screen,
      dup_screen: dup_screen
    } do
      departure = %Departure{
        prediction: %Prediction{
          trip: %Trip{
            headsign: "Lowell (Shuttle)"
          },
          route: route(id: "CR-Lowell Shuttle (shuttle)", line_id: "line-CR-Lowell")
        }
      }

      assert %{variation: nil, headsigns: ["Lowell"]} ==
               Departures.serialize_headsign([departure], bus_shelter_screen)

      assert %{variation: nil, headsigns: ["Lowell"]} ==
               Departures.serialize_headsign([departure], dup_screen)

      departure = %Departure{
        prediction: %Prediction{
          trip: %Trip{
            headsign: "Lowell (Express Shuttle)"
          },
          route: route(id: "Lowell Express Shuttle (shuttle)", line_id: "line-CR-Lowell")
        }
      }

      assert %{variation: "(Express)", headsigns: ["Lowell"]} ==
               Departures.serialize_headsign([departure], bus_shelter_screen)

      assert %{headsigns: ["Lowell (Express)"], variation: nil} ==
               Departures.serialize_headsign([departure], dup_screen)
    end

    test "does not shorten shuttle headsigns on einks", %{gl_eink_screen: gl_eink_screen} do
      departure = %Departure{
        prediction: %Prediction{
          trip: %Trip{
            headsign: "Alewife (Shuttle)"
          },
          route: route(id: "AlewifeShuttle", line_id: "line-Red")
        }
      }

      assert %{headsign: "Alewife", headsigns: ["Alewife"], variation: "(Shuttle)"} ==
               Departures.serialize_headsign([departure], gl_eink_screen)

      departure = %Departure{
        prediction: %Prediction{
          trip: %Trip{
            headsign: "Alewife (Express Shuttle)"
          },
          route: route(id: "AlewifeExpressShuttle", line_id: "line-Red")
        }
      }

      assert %{headsign: "Alewife", headsigns: ["Alewife"], variation: "(Express Shuttle)"} ==
               Departures.serialize_headsign([departure], gl_eink_screen)
    end
  end

  describe "serialize_time_with_crowding/2" do
    setup do
      bus_eink_screen = %Screen{
        app_id: :bus_eink_v2,
        vendor: :gds,
        device_id: "TEST",
        name: "TEST",
        app_params: nil
      }

      bus_shelter_screen = %Screen{
        app_id: :bus_shelter_v2,
        vendor: :lg_mri,
        device_id: "TEST",
        name: "TEST",
        app_params: nil
      }

      dup_screen = %Screen{
        app_id: :dup_v2,
        vendor: :outfront,
        device_id: "TEST",
        name: "TEST",
        app_params: nil
      }

      %{
        bus_eink_screen: bus_eink_screen,
        bus_shelter_screen: bus_shelter_screen,
        dup_screen: dup_screen
      }
    end

    test "identifies BRD from vehicle status", %{bus_shelter_screen: screen} do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          departure_time: ~U[2020-01-01T00:01:10Z],
          route: %Route{type: :subway},
          vehicle: %Vehicle{current_status: :stopped_at, stop_id: "stop-b"},
          stop: %Stop{id: "stop-b"}
        }
      }

      assert %{time: %{type: :text, text: "BRD"}} =
               Departures.serialize_time_with_crowding(departure, screen, now)

      departure = %Departure{
        prediction: %Prediction{
          departure_time: ~U[2020-01-01T00:01:10Z],
          route: %Route{type: :subway},
          vehicle: %Vehicle{current_status: :stopped_at, stop_id: "stop-a"},
          stop: %Stop{id: "stop-b"}
        }
      }

      assert %{time: %{type: :minutes, minutes: 1}} =
               Departures.serialize_time_with_crowding(departure, screen, now)

      departure = %Departure{
        prediction: %Prediction{
          departure_time: ~U[2020-01-01T00:02:10Z],
          route: %Route{type: :subway},
          vehicle: %Vehicle{current_status: :stopped_at},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :minutes, minutes: 2}} =
               Departures.serialize_time_with_crowding(departure, screen, now)

      departure = %Departure{
        prediction: %Prediction{
          departure_time: ~U[2020-01-01T00:02:10Z],
          route: %Route{type: :subway},
          vehicle: %Vehicle{current_status: :in_transit_to},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :minutes, minutes: 2}} =
               Departures.serialize_time_with_crowding(departure, screen, now)
    end

    test "identifies BRD from stop type", %{bus_shelter_screen: screen} do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: nil,
          departure_time: ~U[2020-01-01T00:00:10Z],
          route: %Route{type: :subway},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :text, text: "BRD"}} =
               Departures.serialize_time_with_crowding(departure, screen, now)

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: nil,
          departure_time: ~U[2020-01-01T00:00:40Z],
          route: %Route{type: :subway},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :minutes, minutes: 1}} =
               Departures.serialize_time_with_crowding(departure, screen, now)

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: ~U[2020-01-01T00:00:10Z],
          departure_time: ~U[2020-01-01T00:00:10Z],
          route: %Route{type: :subway},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :text, text: "ARR"}} =
               Departures.serialize_time_with_crowding(departure, screen, now)
    end

    test "does not use BRD for non-subway", %{bus_shelter_screen: screen} do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          departure_time: ~U[2020-01-01T00:01:10Z],
          route: %Route{type: :bus},
          vehicle: %Vehicle{current_status: :stopped_at, stop_id: "stop-b"},
          stop: %Stop{id: "stop-b"}
        }
      }

      assert %{time: %{type: :minutes, minutes: 1}} =
               Departures.serialize_time_with_crowding(departure, screen, now)
    end

    test "identifies ARR", %{bus_shelter_screen: screen} do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: ~U[2020-01-01T00:00:10Z],
          departure_time: ~U[2020-01-01T00:00:10Z],
          route: %Route{type: :subway},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :text, text: "ARR"}} =
               Departures.serialize_time_with_crowding(departure, screen, now)

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: ~U[2020-01-01T00:00:40Z],
          departure_time: ~U[2020-01-01T00:00:40Z],
          route: %Route{type: :subway},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :minutes, minutes: 1}} =
               Departures.serialize_time_with_crowding(departure, screen, now)
    end

    test "uses Now instead of ARR for non-subway", %{bus_shelter_screen: screen} do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: ~U[2020-01-01T00:00:10Z],
          departure_time: ~U[2020-01-01T00:00:10Z],
          route: %Route{type: :bus},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :text, text: "Now"}} =
               Departures.serialize_time_with_crowding(departure, screen, now)
    end

    test "returns Now on e-Ink screens", %{bus_eink_screen: screen} do
      now = ~U[2020-01-01T00:00:00Z]
      departure_time = ~U[2020-01-01T00:00:50Z]

      now_timestamp = %{
        id: nil,
        crowding: nil,
        time: %{text: "Now", type: :text},
        time_in_epoch: DateTime.to_unix(departure_time),
        is_live: false
      }

      serialized_now = now_timestamp

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: departure_time,
          departure_time: departure_time,
          route: %Route{type: :subway}
        }
      }

      assert serialized_now ==
               Departures.serialize_time_with_crowding(departure, screen, now)

      departure_time = ~U[2020-01-01T00:01:10Z]
      serialized_now = %{now_timestamp | time_in_epoch: DateTime.to_unix(departure_time)}

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: departure_time,
          departure_time: departure_time,
          route: %Route{type: :subway}
        }
      }

      assert serialized_now !=
               Departures.serialize_time_with_crowding(departure, screen, now)
    end

    test "doesn't show minute countdown for rail or ferry", %{bus_shelter_screen: screen} do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: ~U[2020-01-01T00:20:00Z],
          departure_time: ~U[2020-01-01T00:20:00Z],
          route: %Route{type: :subway},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :minutes}} =
               Departures.serialize_time_with_crowding(departure, screen, now)

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: ~U[2020-01-01T00:20:00Z],
          departure_time: ~U[2020-01-01T00:20:00Z],
          route: %Route{type: :rail},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :timestamp}} =
               Departures.serialize_time_with_crowding(departure, screen, now)

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: ~U[2020-01-01T00:20:00Z],
          departure_time: ~U[2020-01-01T00:20:00Z],
          route: %Route{type: :bus},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :minutes}} =
               Departures.serialize_time_with_crowding(departure, screen, now)

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: ~U[2020-01-01T00:20:00Z],
          departure_time: ~U[2020-01-01T00:20:00Z],
          route: %Route{type: :ferry},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :timestamp}} =
               Departures.serialize_time_with_crowding(departure, screen, now)
    end

    test "does not show BRD or ARR for scheduled departures", %{dup_screen: screen} do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        schedule: %Schedule{
          arrival_time: nil,
          departure_time: ~U[2020-01-01T00:00:15Z],
          route: %Route{type: :ferry},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :timestamp, hour: 7, minute: 0}} =
               Departures.serialize_time_with_crowding(departure, screen, now)
    end

    test "returns only scheduled time for skipped/cancelled departures", %{
      dup_screen: screen,
      bus_shelter_screen: bus_shelter_screen
    } do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          departure_time: ~U[2020-01-01T00:00:15Z],
          schedule_relationship: :cancelled,
          route: %Route{type: :rail}
        },
        schedule: %Schedule{
          departure_time: ~U[2020-01-01T00:00:15Z],
          route: %Route{type: :rail}
        }
      }

      assert %{time: nil, scheduled_time: %{type: :timestamp}} =
               Departures.serialize_time_with_crowding(departure, screen, now)

      assert %{time: nil, scheduled_time: %{type: :timestamp}} =
               Departures.serialize_time_with_crowding(departure, bus_shelter_screen, now)

      departure = put_in(departure.prediction.schedule_relationship, :skipped)

      assert %{time: nil, scheduled_time: %{type: :timestamp}} =
               Departures.serialize_time_with_crowding(departure, screen, now)

      assert %{time: nil, scheduled_time: %{type: :timestamp}} =
               Departures.serialize_time_with_crowding(departure, bus_shelter_screen, now)
    end

    test "correctly serializes times over an hour away", %{bus_shelter_screen: screen} do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: ~U[2020-01-01T05:20:00Z],
          departure_time: ~U[2020-01-01T05:20:00Z],
          route: %Route{type: :subway},
          stop: %Stop{}
        }
      }

      assert %{id: nil, crowding: nil, time: %{type: :minutes, minutes: 320}} =
               Departures.serialize_time_with_crowding(departure, screen, now)
    end

    test "includes originally scheduled time when it differs from the predicted time",
         %{bus_shelter_screen: bus_shelter_screen, dup_screen: dup_screen} do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: ~U[2020-01-01T02:20:00Z],
          departure_time: ~U[2020-01-01T02:20:00Z],
          route: %Route{type: :rail},
          stop: %Stop{}
        },
        schedule: %Schedule{
          arrival_time: ~U[2020-01-01T02:15:00Z],
          departure_time: ~U[2020-01-01T02:15:00Z],
          route: %Route{type: :rail},
          stop: %Stop{}
        }
      }

      expected_time =
        %{
          id: nil,
          crowding: nil,
          time: %{hour: 9, minute: 20, type: :timestamp},
          scheduled_time: %{hour: 9, minute: 15, type: :timestamp},
          is_live: true,
          time_in_epoch: 1_577_845_200
        }

      assert ^expected_time =
               Departures.serialize_time_with_crowding(departure, dup_screen, now)

      assert ^expected_time =
               Departures.serialize_time_with_crowding(departure, bus_shelter_screen, now)
    end

    test "omits scheduled time when it serializes the same as predicted", %{
      dup_screen: screen,
      bus_shelter_screen: bus_shelter_screen
    } do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: ~U[2020-01-01T02:20:01Z],
          departure_time: ~U[2020-01-01T02:20:01Z],
          route: %Route{type: :rail},
          stop: %Stop{}
        },
        schedule: %Schedule{
          # one second different, so hh:mm serialization is the same
          arrival_time: ~U[2020-01-01T02:20:02Z],
          departure_time: ~U[2020-01-01T02:20:02Z],
          route: %Route{type: :rail},
          stop: %Stop{}
        }
      }

      assert %{scheduled_time: nil} =
               Departures.serialize_time_with_crowding(departure, screen, now)

      assert %{scheduled_time: nil} =
               Departures.serialize_time_with_crowding(departure, bus_shelter_screen, now)
    end

    test "omits scheduled time when predicted time is not a timestamp", %{
      dup_screen: screen,
      bus_shelter_screen: bus_shelter_screen
    } do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: ~U[2020-01-01T00:00:10Z],
          departure_time: ~U[2020-01-01T00:00:10Z],
          route: %Route{type: :bus},
          stop: %Stop{}
        },
        schedule: %Schedule{
          arrival_time: ~U[2020-01-01T00:05:00Z],
          departure_time: ~U[2020-01-01T00:05:00Z],
          route: %Route{type: :bus},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :text}, scheduled_time: nil} =
               Departures.serialize_time_with_crowding(departure, screen, now)

      assert %{time: %{type: :text}, scheduled_time: nil} =
               Departures.serialize_time_with_crowding(departure, bus_shelter_screen, now)
    end

    test "omits scheduled time when departure has no schedule", %{
      dup_screen: screen,
      bus_shelter_screen: bus_shelter_screen
    } do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: ~U[2020-01-01T02:20:00Z],
          departure_time: ~U[2020-01-01T02:20:00Z],
          route: %Route{type: :rail},
          stop: %Stop{}
        }
      }

      assert %{scheduled_time: nil} =
               Departures.serialize_time_with_crowding(departure, screen, now)

      assert %{scheduled_time: nil} =
               Departures.serialize_time_with_crowding(departure, bus_shelter_screen, now)
    end

    test "serializes stops away status when provided", %{dup_screen: screen} do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          departure_time: ~U[2020-01-01T00:05:00Z],
          route: %Route{type: :subway},
          stop: %Stop{}
        }
      }

      # 3 stops away
      departure_3_stops_away = put_in(departure.prediction.status, "Stopped 3 stops away")

      assert %{time: %{type: :status, pages: ["Stopped", "3 stops away"]}} =
               Departures.serialize_time_with_crowding(departure_3_stops_away, screen, now)

      # 1 stop away (singular)
      departure_1_stop_away = put_in(departure.prediction.status, "Stopped 1 stop away")

      assert %{time: %{type: :status, pages: ["Stopped", "1 stop away"]}} =
               Departures.serialize_time_with_crowding(departure_1_stop_away, screen, now)

      # Non-matching status falls back to normal time serialization
      departure_no_status = put_in(departure.prediction.status, "Waiting to depart")

      assert %{time: %{type: :minutes}} =
               Departures.serialize_time_with_crowding(departure_no_status, screen, now)
    end

    test "does not serialize status for non DUP screens", %{
      bus_eink_screen: bus_eink_screen,
      bus_shelter_screen: bus_shelter_screen
    } do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          departure_time: ~U[2020-01-01T00:05:00Z],
          route: %Route{type: :subway},
          status: "Stopped 9 stops away",
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :minutes}} =
               Departures.serialize_time_with_crowding(departure, bus_eink_screen, now)

      assert %{time: %{type: :minutes}} =
               Departures.serialize_time_with_crowding(departure, bus_shelter_screen, now)
    end

    test "is not live data for scheduled rail", %{dup_screen: screen} do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        schedule: %Schedule{
          arrival_time: nil,
          departure_time: ~U[2020-01-01T00:00:15Z],
          route: %Route{type: :rail},
          stop: %Stop{}
        }
      }

      assert %{time: %{type: :timestamp, hour: 7, minute: 0}, is_live: false} =
               Departures.serialize_time_with_crowding(departure, screen, now)
    end

    test "is live data for rail that has predictions and scheduled data", %{dup_screen: screen} do
      now = ~U[2020-01-01T00:00:00Z]

      departure = %Departure{
        prediction: %Prediction{
          arrival_time: ~U[2020-01-01T02:20:00Z],
          departure_time: ~U[2020-01-01T02:20:00Z],
          route: %Route{type: :rail},
          stop: %Stop{}
        },
        schedule: %Schedule{
          arrival_time: ~U[2020-01-01T02:20:00Z],
          departure_time: ~U[2020-01-01T02:20:00Z],
          route: %Route{type: :rail},
          stop: %Stop{}
        }
      }

      assert %{is_live: true} =
               Departures.serialize_time_with_crowding(departure, screen, now)
    end
  end

  describe "slot_names/1" do
    test "returns the slot names specified" do
      instance = %Departures{slot_names: [:abc]}
      assert [:abc] == WidgetInstance.slot_names(instance)
    end
  end

  describe "page_groups/1" do
    test "has its own group on Pre-Fare screens" do
      instance = %Departures{screen: struct(Screen, app_params: struct(PreFare))}
      assert WidgetInstance.page_groups(instance) == [:departures]
    end

    test "has no groups on other screen types" do
      instance = %Departures{screen: struct(Screen, app_params: struct(BusShelter))}
      assert WidgetInstance.page_groups(instance) == []
    end
  end

  describe "widget_type/1" do
    test "returns departures" do
      instance = %Departures{sections: []}
      assert :departures == WidgetInstance.widget_type(instance)
    end
  end

  describe "audio_serialize/1" do
    test "returns map with sections key" do
      instance = %Departures{}

      assert %{sections: _sections} = WidgetInstance.audio_serialize(instance)
    end
  end

  describe "audio_serialize_section/3" do
    @now ~U[2020-01-01T00:00:00Z]

    @prediction %Prediction{
      arrival_time: ~U[2020-01-01T09:00:00Z],
      route: %Route{id: "Red", type: :subway},
      trip: %Trip{headsign: "Test"},
      stop: %Stop{id: "place-test"}
    }

    setup do
      screen = struct(Screen, %{app_id: :gl_eink_v2})

      wayfinding_info = %WayfindingInformation{
        image_path: "mock/path/to/image.webp",
        read_as: "Wayfinding info to read",
        schedule: []
      }

      section = %NormalSection{
        rows: [],
        header: %Header{
          title: "Section Header",
          subtitle: nil,
          wayfinding_information: wayfinding_info
        },
        layout: %Layout{}
      }

      %{screen: screen, section: section}
    end

    test "can serialize a :normal_section", %{screen: screen, section: section} do
      assert %{
               type: :normal_section,
               departure_groups: [],
               header: "Section Header"
             } = Departures.audio_serialize_section(section, screen, @now)
    end

    test "uses the `read_as` header property if available" do
      screen = struct(Screen, %{app_id: :gl_eink_v2})

      section = %NormalSection{
        rows: [],
        header: %Header{
          title: "Section Header",
          read_as: "A special audio-only value",
          subtitle: "Section Subtitle"
        },
        layout: %Layout{}
      }

      assert %{header: "A special audio-only value"} =
               Departures.audio_serialize_section(section, screen, @now)
    end

    test "includes the `subtitle` header property if available, filtering out markdown" do
      screen = struct(Screen, %{app_id: :gl_eink_v2})

      section = %NormalSection{
        rows: [],
        header: %Header{title: "Section Header", subtitle: "Section **Subtitle**"},
        layout: %Layout{}
      }

      assert %{header: "Section Header. Section Subtitle"} =
               Departures.audio_serialize_section(section, screen, @now)
    end

    test "respects the configured layout's maximum number of departures" do
      screen = struct(Screen, %{app_id: :bus_shelter_v2})

      max_limited_section = %NormalSection{
        rows: [
          %Departure{prediction: @prediction},
          %Departure{prediction: @prediction},
          %Departure{prediction: %{@prediction | route: route(id: "1", type: :bus)}},
          %Departure{prediction: %{@prediction | route: route(id: "2", type: :bus)}}
        ],
        header: %Header{},
        layout: %Layout{max: 3}
      }

      base_limited_section = %NormalSection{max_limited_section | layout: %Layout{base: 2}}

      assert %{
               departure_groups: [
                 {:normal, %{times_with_crowding: [_one, _two]}},
                 {:normal, %{times_with_crowding: [_three]}}
               ]
             } = Departures.audio_serialize_section(max_limited_section, screen, @now)

      assert %{departure_groups: [{:normal, %{times_with_crowding: [_one, _two]}}]} =
               Departures.audio_serialize_section(base_limited_section, screen, @now)
    end

    test "always limits to one departure per group in destination grouping mode" do
      screen = struct(Screen, %{app_id: :bus_shelter_v2})

      section = %NormalSection{
        rows: [
          %Departure{
            prediction: %{
              @prediction
              | arrival_time: ~U[2020-01-01T09:00:00Z],
                route: route(id: "1", type: :bus)
            }
          },
          %Departure{
            prediction: %{
              @prediction
              | arrival_time: ~U[2020-01-01T09:10:00Z],
                route: route(id: "1", type: :bus)
            }
          },
          %Departure{
            prediction: %{
              @prediction
              | arrival_time: ~U[2020-01-01T09:00:00Z],
                route: route(id: "2", type: :bus)
            }
          },
          %Departure{
            prediction: %{
              @prediction
              | arrival_time: ~U[2020-01-01T09:15:00Z],
                route: route(id: "2", type: :bus)
            }
          }
        ],
        grouping_type: :destination,
        header: %Header{},
        layout: %Layout{}
      }

      assert %{
               departure_groups: [
                 {:normal, %{route: %{id: "1"}, times_with_crowding: [_]}},
                 {:normal, %{route: %{id: "2"}, times_with_crowding: [_]}}
               ]
             } = Departures.audio_serialize_section(section, screen, @now)
    end

    test "keeps matching countdown and headway audio groups separate" do
      route = route(id: "Green-D", type: :light_rail, line_id: "line-Green")

      departure = %Departure{
        prediction: %Prediction{
          @prediction
          | arrival_time: DateTime.add(@now, 60),
            route: route,
            trip: %Trip{headsign: "Riverside", direction_id: 0}
        }
      }

      headway = %NormalSection.HeadwayRow{
        route: route,
        direction_id: 0,
        range: {7, 12},
        displayed_headsign: "Riverside"
      }

      for app_id <- [:busway_v2, :bus_shelter_v2],
          rows <- [[departure, headway], [headway, departure]] do
        screen = struct(Screen, app_id: app_id)
        section = %NormalSection{rows: rows, layout: %Layout{}, header: %Header{}}

        %{departure_groups: groups} = Departures.audio_serialize_section(section, screen, @now)

        expected_times =
          Enum.map(rows, fn
            %Departure{} -> %{type: :minutes, minutes: 1}
            ^headway -> %{type: :headway, range: %{lo: 7, hi: 12}}
          end)

        assert Enum.map(groups, fn {:normal, row} ->
                 assert [%{time: time}] = row.times_with_crowding
                 time
               end) == expected_times
      end
    end

    test "busway_v2 return 1 departure time if first departure is > 2 minutes away" do
      screen = struct(Screen, %{app_id: :busway_v2})

      section = %NormalSection{
        rows: [
          %Departure{
            prediction: %Prediction{
              arrival_time: ~U[2020-01-01T00:05:00Z],
              route: route(id: "1", type: :subway),
              trip: %Trip{headsign: "Test"},
              stop: %Stop{id: "place-test"}
            }
          },
          %Departure{
            prediction: %Prediction{
              arrival_time: ~U[2020-01-01T02:01:00Z],
              route: route(id: "1", type: :subway),
              trip: %Trip{headsign: "Test"},
              stop: %Stop{id: "place-test"}
            }
          }
        ],
        header: %Header{},
        layout: %Layout{}
      }

      assert %{
               departure_groups: [
                 {:normal,
                  %{
                    id: "1B2M2Y8AsgTpgAmY7PhCfg==",
                    type: :departure_row,
                    headsign: %{headsigns: ["Test"], variation: nil},
                    route: %{track_number: nil, vehicle_type: :train, route_text: nil},
                    times_with_crowding: [
                      %{id: nil, time: %{type: :minutes, minutes: 5}, crowding: nil}
                    ]
                  }}
               ]
             } = Departures.audio_serialize_section(section, screen, @now)
    end

    test "busway_v2 return 2 departure times if first departure is <= 2 minutes away" do
      screen = struct(Screen, %{app_id: :busway_v2})

      section = %NormalSection{
        rows: [
          %Departure{
            prediction: %Prediction{
              arrival_time: ~U[2020-01-01T00:01:00Z],
              route: route(id: "2", type: :subway),
              trip: %Trip{headsign: "Test"},
              stop: %Stop{id: "place-test"}
            }
          },
          %Departure{
            prediction: %Prediction{
              arrival_time: ~U[2020-01-01T00:02:00Z],
              route: route(id: "2", type: :subway),
              trip: %Trip{headsign: "Test"},
              stop: %Stop{id: "place-test"}
            }
          }
        ],
        header: %Header{},
        layout: %Layout{}
      }

      assert %{
               departure_groups: [
                 {:normal,
                  %{
                    id: "1B2M2Y8AsgTpgAmY7PhCfg==",
                    type: :departure_row,
                    headsign: %{headsigns: ["Test"], variation: nil},
                    route: %{track_number: nil, vehicle_type: :train, route_text: nil},
                    times_with_crowding: [
                      %{id: nil, time: %{type: :minutes, minutes: 1}, crowding: nil},
                      %{id: nil, time: %{type: :minutes, minutes: 2}, crowding: nil}
                    ]
                  }}
               ]
             } = Departures.audio_serialize_section(section, screen, @now)
    end

    test "non-busway screen types always use a max of 2 departures" do
      screen = struct(Screen, %{app_id: :gl_eink_v2})

      section = %NormalSection{
        rows: [
          %Departure{
            prediction: %Prediction{
              arrival_time: ~U[2020-01-01T00:05:00Z],
              route: route(id: "1", type: :subway),
              trip: %Trip{headsign: "Test"},
              stop: %Stop{id: "place-test"}
            }
          },
          %Departure{
            prediction: %Prediction{
              arrival_time: ~U[2020-01-01T00:06:00Z],
              route: route(id: "1", type: :subway),
              trip: %Trip{headsign: "Test"},
              stop: %Stop{id: "place-test"}
            }
          },
          %Departure{
            prediction: %Prediction{
              arrival_time: ~U[2020-01-01T00:07:00Z],
              route: route(id: "1", type: :subway),
              trip: %Trip{headsign: "Test"},
              stop: %Stop{id: "place-test"}
            }
          }
        ],
        header: %Header{},
        layout: %Layout{}
      }

      assert %{
               departure_groups: [
                 {:normal,
                  %{
                    type: :departure_row,
                    headsign: %{headsign: "Test", variation: nil},
                    route: %{track_number: nil, vehicle_type: :train, route_text: nil},
                    times_with_crowding: [
                      %{id: nil, time: %{type: :minutes, minutes: 5}, crowding: nil},
                      %{id: nil, time: %{type: :minutes, minutes: 6}, crowding: nil}
                    ]
                  }}
               ]
             } = Departures.audio_serialize_section(section, screen, @now)
    end

    test "doesn't set a wayfinding_readout when the schedule is empty", %{
      section: section,
      screen: screen
    } do
      section = update_wayfinding_in_section(section, %{schedule: []})

      assert %{wayfinding_readout: nil} =
               Departures.audio_serialize_section(section, screen, @now)
    end

    test "sets a wayfinding_readout when the schedule has nil start & end times", %{
      section: section,
      screen: screen
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [%ScheduleConfig{start_dt: nil, end_dt: nil}]
        })

      assert %{wayfinding_readout: "Wayfinding info to read"} =
               Departures.audio_serialize_section(section, screen, @now)
    end

    test "sets a wayfinding_readout when the schedule has a start time before now", %{
      section: section,
      screen: screen
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [%ScheduleConfig{start_dt: DateTime.add(@now, -1), end_dt: nil}]
        })

      assert %{
               wayfinding_readout: "Wayfinding info to read"
             } = Departures.audio_serialize_section(section, screen, @now)
    end

    test "sets wayfinding_readout to nil when the schedule has a start time after now", %{
      section: section,
      screen: screen
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [%ScheduleConfig{start_dt: DateTime.add(@now, 1), end_dt: nil}]
        })

      assert %{wayfinding_readout: nil} =
               Departures.audio_serialize_section(section, screen, @now)
    end

    test "sets a wayfinding_readout when the schedule has an end time after now", %{
      section: section,
      screen: screen
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [%ScheduleConfig{start_dt: nil, end_dt: DateTime.add(@now, 1)}]
        })

      assert %{wayfinding_readout: "Wayfinding info to read"} =
               Departures.audio_serialize_section(section, screen, @now)
    end

    test "sets wayfinding_readout to nil when the schedule has an end time before now", %{
      section: section,
      screen: screen
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [%ScheduleConfig{start_dt: nil, end_dt: DateTime.add(@now, -1)}]
        })

      assert %{wayfinding_readout: nil} =
               Departures.audio_serialize_section(section, screen, @now)
    end

    test "sets a wayfinding_readout when the schedule is inside of a schedule window", %{
      section: section,
      screen: screen
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [
            %ScheduleConfig{start_dt: DateTime.add(@now, -1), end_dt: DateTime.add(@now, 1)}
          ]
        })

      assert %{wayfinding_readout: "Wayfinding info to read"} =
               Departures.audio_serialize_section(section, screen, @now)
    end

    test "sets a wayfinding_readout when any schedule applies", %{
      section: section,
      screen: screen
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [
            %ScheduleConfig{start_dt: DateTime.add(@now, -2), end_dt: DateTime.add(@now, -1)},
            %ScheduleConfig{start_dt: @now, end_dt: DateTime.add(@now, 1)}
          ]
        })

      assert %{
               wayfinding_readout: "Wayfinding info to read"
             } = Departures.audio_serialize_section(section, screen, @now)
    end

    test "sets wayfinding_readout to nil when it is outside of the schedule window", %{
      section: section,
      screen: screen
    } do
      section =
        update_wayfinding_in_section(section, %{
          schedule: [
            %ScheduleConfig{start_dt: DateTime.add(@now, -2), end_dt: DateTime.add(@now, -1)}
          ]
        })

      assert %{wayfinding_readout: nil} =
               Departures.audio_serialize_section(section, screen, @now)
    end
  end

  describe "audio_sort_key/1" do
    test "uses instance order as secondary value" do
      instance = %Departures{order: 8}
      assert [1, 8] == WidgetInstance.audio_sort_key(instance)
    end
  end

  describe "audio_valid_candidate?/1" do
    test "returns true" do
      instance = %Departures{}
      assert WidgetInstance.audio_valid_candidate?(instance)
    end
  end

  describe "audio_view/1" do
    test "returns DeparturesView" do
      instance = %Departures{}
      assert ScreensWeb.V2.Audio.DeparturesView == WidgetInstance.audio_view(instance)
    end
  end
end
