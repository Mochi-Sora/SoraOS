// SoraOS default layout: a centered floating dock containing the application
// launcher (left) and the Icons-only Task Manager (user-pinned apps plus
// running windows). There is no system tray; the top-center SoraOS island
// owns notifications and system status.

var panel = new Panel

panel.location = "bottom"
panel.alignment = "center"
panel.lengthMode = "fit"
panel.height = 2 * Math.ceil(gridUnit * 3 / 2)
panel.floating = true
panel.hiding = "none"
panel.opacity = "translucent"

var launcher = panel.addWidget("org.kde.plasma.kickoff")
launcher.currentConfigGroup = ["Shortcuts"]
launcher.writeConfig("global", "Alt+F1")
launcher.currentConfigGroup = ["General"]
launcher.writeConfig("icon", "soraos-moon")

var dock = panel.addWidget("org.kde.plasma.icontasks")
dock.currentConfigGroup = ["General"]
dock.writeConfig("launchers", [
    "applications:firefox.desktop",
    "applications:org.kde.dolphin.desktop",
    "applications:systemsettings.desktop",
    "applications:org.kde.konsole.desktop"
])
