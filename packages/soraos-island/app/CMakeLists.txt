cmake_minimum_required(VERSION 3.20)
project(soraos-island VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)

find_package(Qt6 6.6 REQUIRED COMPONENTS Core Gui Qml Quick QuickControls2 Concurrent DBus WebSockets)
find_package(KF6WindowSystem REQUIRED)
find_package(LayerShellQt REQUIRED)

qt_add_executable(soraos-island
    main.cpp
    settings.h settings.cpp
    dbutil.h
    themeiconprovider.h themeiconprovider.cpp
    mediacontroller.h mediacontroller.cpp
    notificationserver.h notificationserver.cpp
    calendarcontroller.h calendarcontroller.cpp
    systemcontroller.h systemcontroller.cpp
    agentclient.h agentclient.cpp
)

qt_add_resources(soraos-island "island_qml"
    PREFIX "/"
    FILES
        qml/Main.qml
        qml/IslandPanel.qml
        qml/IslandButton.qml
        qml/IslandComboBox.qml
        qml/MediaTab.qml
        qml/CalendarTab.qml
        qml/AgentTab.qml
        qml/ControlsTab.qml
        qml/SettingsPanel.qml
        qml/NotificationsPanel.qml
)

target_link_libraries(soraos-island PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Quick
    Qt6::QuickControls2
    Qt6::Concurrent
    Qt6::DBus
    Qt6::WebSockets
    KF6::WindowSystem
    LayerShellQt::Interface
)

install(TARGETS soraos-island RUNTIME DESTINATION bin)
