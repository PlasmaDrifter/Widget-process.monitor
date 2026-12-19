import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Layouts
import org.kde.iconthemes as KIconThemes
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami

KCM.SimpleKCM {
    id: page

    property alias cfg_refreshInterval: refreshSpin.value
    property int cfg_refreshIntervalDefault: 3
    property alias cfg_colorizeIcon: colorizeCheck.checked
    property bool cfg_colorizeIconDefault: false
    property alias cfg_iconSize: iconSizeSpin.value
    property int cfg_iconSizeDefault: 22
    property alias cfg_systemUptimeDisplay: uptimeDisplayCombo.currentIndex
    property int cfg_systemUptimeDisplayDefault: 2
    property alias cfg_useCustomInfoColor: customInfoColorCheck.checked
    property bool cfg_useCustomInfoColorDefault: false
    property alias cfg_uptimeValueColor: uptimeColorRow.colorValue
    property string cfg_uptimeValueColorDefault: "#3daee9"
    property alias cfg_tempColorByThreshold: tempThresholdCheck.checked
    property bool cfg_tempColorByThresholdDefault: true
    property alias cfg_tempWarmThreshold: warmThresholdSpin.value
    property int cfg_tempWarmThresholdDefault: 65
    property alias cfg_tempHotThreshold: hotThresholdSpin.value
    property int cfg_tempHotThresholdDefault: 80
    property alias cfg_useCustomTempColors: customTempColorsCheck.checked
    property bool cfg_useCustomTempColorsDefault: false
    property alias cfg_tempCoolColor: coolColorRow.colorValue
    property string cfg_tempCoolColorDefault: "#27ae60"
    property alias cfg_tempWarmColor: warmColorRow.colorValue
    property string cfg_tempWarmColorDefault: "#f67400"
    property alias cfg_tempHotColor: hotColorRow.colorValue
    property string cfg_tempHotColorDefault: "#da4453"
    // cfg_baseIconColor and cfg_iconName are handled manually below since
    // they need custom widgets (icon picker button, color swatch/dialog)
    // that plain aliases can't express.
    property string cfg_baseIconColor: "#c73aa8"
    property string cfg_baseIconColorDefault: "#c73aa8"
    property string cfg_iconName: "utilities-system-monitor"
    property string cfg_iconNameDefault: "utilities-system-monitor"

    Component.onCompleted: {
        if (warmThresholdSpin.value >= hotThresholdSpin.value) {
            if (warmThresholdSpin.value < hotThresholdSpin.to)
                hotThresholdSpin.value = Math.min(hotThresholdSpin.to, warmThresholdSpin.value + 1);
            else
                warmThresholdSpin.value = Math.max(warmThresholdSpin.from, hotThresholdSpin.value - 1);
        }
    }

    Kirigami.FormLayout {

    component InfoColorRow: RowLayout {
        id: colorRow

        property string colorValue: "#3daee9"
        property string defaultColor: "#3daee9"
        property string dialogTitle: i18n("Choose Color")

        spacing: Kirigami.Units.smallSpacing
        opacity: enabled ? 1 : 0.4

        Rectangle {
            Layout.preferredWidth: Kirigami.Units.iconSizes.medium
            Layout.preferredHeight: Kirigami.Units.iconSizes.medium
            radius: 4
            color: colorRow.colorValue
            border.color: Kirigami.Theme.disabledTextColor
            border.width: 1

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: rowColorDialog.open()
            }

        }

        QQC2.Button {
            text: i18n("Choose Color…")
            onClicked: rowColorDialog.open()
        }

        QQC2.ToolButton {
            icon.name: "edit-clear"
            text: i18n("Reset to default")
            display: QQC2.AbstractButton.IconOnly
            onClicked: colorRow.colorValue = colorRow.defaultColor
            QQC2.ToolTip.text: text
            QQC2.ToolTip.visible: hovered
        }

        ColorDialog {
            id: rowColorDialog

            title: colorRow.dialogTitle
            selectedColor: colorRow.colorValue
            onAccepted: colorRow.colorValue = selectedColor.toString()
        }

    }

    RowLayout {
        Kirigami.FormData.label: i18n("Panel icon:")
        spacing: Kirigami.Units.smallSpacing

        QQC2.Button {
            readonly property string effectiveIcon: page.cfg_iconName.length > 0 ? page.cfg_iconName : "utilities-system-monitor"
            readonly property bool isBundledSvg: effectiveIcon.endsWith(".svg") && !effectiveIcon.includes("/")
            readonly property bool isIconUri: effectiveIcon.indexOf(":/") !== -1
            readonly property bool isAbsPath: effectiveIcon.startsWith("/")

            icon.name: (!isBundledSvg && !isIconUri && !isAbsPath) ? effectiveIcon : ""
            icon.source: isBundledSvg
                ? Qt.resolvedUrl("../icons/" + effectiveIcon)
                : (isIconUri ? effectiveIcon : (isAbsPath ? ("file://" + effectiveIcon) : ""))
            text: i18n("Choose Icon…")
            onClicked: iconDialog.open()
        }

        QQC2.ToolButton {
            icon.name: "edit-clear"
            text: i18n("Reset to default")
            display: QQC2.AbstractButton.IconOnly
            onClicked: page.cfg_iconName = "utilities-system-monitor"
            QQC2.ToolTip.text: text
            QQC2.ToolTip.visible: hovered
        }

    }

    KIconThemes.IconDialog {
        id: iconDialog

        onIconNameChanged: (iconName) => {
            if (iconName.length > 0)
                page.cfg_iconName = iconName;

        }
    }

    QQC2.CheckBox {
        id: colorizeCheck

        Kirigami.FormData.label: i18n("Colourize icon:")
        text: i18n("Tint icon with a custom colour")
    }

    QQC2.SpinBox {
        id: iconSizeSpin

        Kirigami.FormData.label: i18n("Icon size (px):")
        from: 12
        to: 128
        stepSize: 2
        textFromValue: function(value, locale) {
            return value + " px";
        }
        valueFromText: function(text, locale) {
            var parsed = parseInt(text, 10);
            if (isNaN(parsed))
                return iconSizeSpin.value;

            return Math.max(iconSizeSpin.from, Math.min(iconSizeSpin.to, parsed));
        }
    }

    RowLayout {
        Kirigami.FormData.label: i18n("Icon colour:")
        spacing: Kirigami.Units.smallSpacing
        enabled: colorizeCheck.checked
        opacity: colorizeCheck.checked ? 1 : 0.4

        Rectangle {
            Layout.preferredWidth: Kirigami.Units.iconSizes.medium
            Layout.preferredHeight: Kirigami.Units.iconSizes.medium
            radius: 4
            color: page.cfg_baseIconColor
            border.color: Kirigami.Theme.disabledTextColor
            border.width: 1

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: colorDialog.open()
            }

        }

        QQC2.Button {
            text: i18n("Choose Color…")
            onClicked: colorDialog.open()
        }

        QQC2.ToolButton {
            icon.name: "edit-clear"
            text: i18n("Reset to default")
            display: QQC2.AbstractButton.IconOnly
            onClicked: page.cfg_baseIconColor = "#c73aa8"
            QQC2.ToolTip.text: text
            QQC2.ToolTip.visible: hovered
        }

    }

    ColorDialog {
        id: colorDialog

        title: i18n("Choose Panel Icon Color")
        selectedColor: page.cfg_baseIconColor
        onAccepted: page.cfg_baseIconColor = selectedColor.toString()
    }

    QQC2.SpinBox {
        id: refreshSpin

        Kirigami.FormData.label: i18n("Refresh interval (seconds):")
        from: 1
        to: 60
    }

    QQC2.ComboBox {
        id: uptimeDisplayCombo
        Kirigami.FormData.label: i18n("System uptime display:")
        model: [
            i18n("Disabled"),
            i18n("Name Column Header"),
            i18n("Bottom Status Bar")
        ]
    }

    Kirigami.Separator {
        Kirigami.FormData.isSection: true
        Kirigami.FormData.label: i18n("Top Info Bar Colors")
    }

    QQC2.CheckBox {
        id: customInfoColorCheck

        Kirigami.FormData.label: i18n("Uptime value:")
        text: i18n("Use custom color (default: theme accent)")
    }

    InfoColorRow {
        id: uptimeColorRow

        Kirigami.FormData.label: i18n("Uptime color:")
        defaultColor: "#3daee9"
        dialogTitle: i18n("Choose Uptime Value Color")
        enabled: customInfoColorCheck.checked
    }

    QQC2.CheckBox {
        id: tempThresholdCheck

        Kirigami.FormData.label: i18n("Temperature colors:")
        text: i18n("Color by thermal thresholds")
    }

    QQC2.SpinBox {
        id: warmThresholdSpin

        Kirigami.FormData.label: i18n("Warm threshold (°C):")
        from: 30
        to: 110
        enabled: tempThresholdCheck.checked
        onValueModified: {
            if (hotThresholdSpin.value <= value)
                hotThresholdSpin.value = Math.min(hotThresholdSpin.to, value + 1);

        }
    }

    QQC2.SpinBox {
        id: hotThresholdSpin

        Kirigami.FormData.label: i18n("Hot threshold (°C):")
        from: 35
        to: 120
        enabled: tempThresholdCheck.checked
        onValueModified: {
            if (warmThresholdSpin.value >= value)
                warmThresholdSpin.value = Math.max(warmThresholdSpin.from, value - 1);

        }
    }

    QQC2.CheckBox {
        id: customTempColorsCheck

        Kirigami.FormData.label: i18n("Custom temp palette:")
        text: i18n("Use custom cool / warm / hot colors")
        enabled: tempThresholdCheck.checked
    }

    InfoColorRow {
        id: coolColorRow

        Kirigami.FormData.label: i18n("Cool color:")
        defaultColor: "#27ae60"
        dialogTitle: i18n("Choose Cool Temperature Color")
        enabled: tempThresholdCheck.checked && customTempColorsCheck.checked
    }

    InfoColorRow {
        id: warmColorRow

        Kirigami.FormData.label: i18n("Warm color:")
        defaultColor: "#f67400"
        dialogTitle: i18n("Choose Warm Temperature Color")
        enabled: tempThresholdCheck.checked && customTempColorsCheck.checked
    }

    InfoColorRow {
        id: hotColorRow

        Kirigami.FormData.label: i18n("Hot color:")
        defaultColor: "#da4453"
        dialogTitle: i18n("Choose Hot Temperature Color")
        enabled: tempThresholdCheck.checked && customTempColorsCheck.checked
    }

    }

}
