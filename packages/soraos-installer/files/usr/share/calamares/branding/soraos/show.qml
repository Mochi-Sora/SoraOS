/* SoraOS slideshow shown while Calamares writes the installed system. */

import QtQuick 2.0;
import calamares.slideshow 1.0;

Presentation
{
    id: presentation

    textColor: "#e6edf3"
    titleColor: "#bb9af7"
    fontFamily: "DejaVu Sans"

    Rectangle {
        anchors.fill: parent
        z: -1
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#0d1117" }
            GradientStop { position: 1.0; color: "#161b26" }
        }
    }

    function nextSlide() {
        presentation.goToNextSlide();
    }

    Timer {
        interval: 5000
        running: presentation.activatedInCalamares
        repeat: true
        onTriggered: nextSlide()
    }

    Slide {
        Image {
            id: logo
            source: "logo.png"
            width: 160
            height: 160
            fillMode: Image.PreserveAspectFit
            anchors.centerIn: parent
        }
        Text {
            anchors.horizontalCenter: logo.horizontalCenter
            anchors.top: logo.bottom
            anchors.topMargin: 18
            text: "Installing SoraOS"
            color: "#e6edf3"
            font.pixelSize: 26
            font.bold: true
        }
        Text {
            anchors.horizontalCenter: logo.horizontalCenter
            anchors.top: logo.bottom
            anchors.topMargin: 54
            text: "Arch underneath. SoraPlatform on top."
            color: "#8b949e"
            font.pixelSize: 15
        }
    }

    Slide {
        centeredText: qsTr("SoraOS installs from the same signed repositories it will use after installation.")
    }

    Slide {
        centeredText: qsTr("Your updates stay on the Arch path: sudo pacman -Syu.")
    }

    Slide {
        centeredText: qsTr("SoraOS is part of SoraPlatform: SoraAgent, SoraDesk, and the open desktop layer.")
    }

    function onActivate() {
        presentation.currentSlide = 0;
    }

    function onLeave() {
    }
}
