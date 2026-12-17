/* SoraOS license and notes page for Calamares (notesqml module). */

import io.calamares.ui 1.0

import QtQuick 2.7
import QtQuick.Controls 2.2
import QtQuick.Window 2.2
import QtQuick.Layouts 1.3

Item {
    width: 740
    height: 420

    Rectangle {
        anchors.fill: parent
        color: "#0d1117"
        radius: 8

        Flickable {
            id: flick
            anchors.fill: parent
            anchors.margins: 20
            contentWidth: width
            contentHeight: content.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ScrollBar.vertical: ScrollBar {
                id: fscrollbar
                width: 10
                policy: ScrollBar.AsNeeded
            }

            ColumnLayout {
                id: content
                width: flick.width - fscrollbar.width - 4
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14

                    Image {
                        source: "logo.png"
                        sourceSize.width: 72
                        sourceSize.height: 72
                        fillMode: Image.PreserveAspectFit
                    }

                    ColumnLayout {
                        spacing: 2

                        Text {
                            text: Branding.string(Branding.VersionedName)
                            color: "#bb9af7"
                            font.pixelSize: 26
                            font.bold: true
                        }

                        Text {
                            text: "Arch-based OS · AGPL-3.0-only"
                            color: "#8b949e"
                            font.pixelSize: 13
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    color: "#e6edf3"
                    font.pixelSize: 15
                    lineHeight: 1.3
                    wrapMode: Text.WordWrap
                    textFormat: Text.RichText
                    text: "<p><b>SoraOS</b> is an Arch-based OS developed by Mochi Sora (Tam Kuan Hou), released under <b>AGPL-3.0-only</b>.</p>"
                }

                Text {
                    Layout.fillWidth: true
                    color: "#e6edf3"
                    font.pixelSize: 15
                    lineHeight: 1.35
                    wrapMode: Text.WordWrap
                    textFormat: Text.RichText
                    linkColor: "#7aa2f7"
                    text: "<p>If you've got any questions or run into problems with the OS or the project, feel free to reach out:</p>" +
                          "<p>" +
                          "Discord: <a href=\"https://discord.gg/s8W6JfBSMH\">discord.gg/s8W6JfBSMH</a><br/>" +
                          "GitHub (issues/PRs): <a href=\"https://github.com/Mochi-Sora/SoraOS\">github.com/Mochi-Sora/SoraOS</a><br/>" +
                          "X: <a href=\"https://x.com/mochi_sora\">x.com/mochi_sora</a><br/>" +
                          "Reddit: <a href=\"https://www.reddit.com/user/Mochi-Sora/\">reddit.com/user/Mochi-Sora</a>" +
                          "</p>"
                    onLinkActivated: function(link) {
                        Qt.openUrlExternally(link);
                    }
                }

                Text {
                    Layout.fillWidth: true
                    color: "#8b949e"
                    font.pixelSize: 13
                    wrapMode: Text.WordWrap
                    textFormat: Text.RichText
                    linkColor: "#7aa2f7"
                    text: "The full license text ships with SoraOS at <code>/usr/share/licenses/soraos-release/LICENSE</code> — " +
                          "<a href=\"file:///usr/share/licenses/soraos-release/LICENSE\">open the local copy</a>, or read the " +
                          "<a href=\"https://github.com/Mochi-Sora/SoraOS/blob/main/LICENSE\">license on GitHub</a>."
                    onLinkActivated: function(link) {
                        Qt.openUrlExternally(link);
                    }
                }
            }
        }
    }
}
