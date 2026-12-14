import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2

import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root
    preferredRepresentation: compactRepresentation
    preloadFullRepresentation: false

    readonly property color iconColor:
    Plasmoid.configuration.baseIconColor.length > 0
    ? Plasmoid.configuration.baseIconColor
    : "#c73aa8"

    readonly property bool colorizeIcon: Plasmoid.configuration.colorizeIcon
    readonly property int configuredIconSize: Plasmoid.configuration.iconSize || 22
    readonly property string rawIconName: Plasmoid.configuration.iconName || "ksysguard"
    readonly property var effectiveIconSource: (rawIconName.endsWith(".svg") && !rawIconName.includes("/"))
        ? Qt.resolvedUrl("../icons/" + rawIconName)
        : rawIconName

    Plasmoid.title: i18n("Processor Utility")
    toolTipMainText: ""
    toolTipSubText: ""

    compactRepresentation: MouseArea {
        Layout.minimumWidth:    root.configuredIconSize
        Layout.minimumHeight:   root.configuredIconSize
        Layout.preferredWidth:  root.configuredIconSize
        Layout.preferredHeight: root.configuredIconSize

        onClicked: root.expanded = !root.expanded

        Kirigami.Icon {
            anchors.centerIn: parent
            width: root.configuredIconSize
            height: root.configuredIconSize
            roundToIconSize: false
            source: root.effectiveIconSource
            color:  root.colorizeIcon ? root.iconColor : "transparent"
            isMask: root.colorizeIcon
        }
    }

    fullRepresentation: FullRepresentation {}
}
