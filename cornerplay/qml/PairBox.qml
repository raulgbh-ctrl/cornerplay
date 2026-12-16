import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
KDialog {
    id: pairBox
    objectName: "pairBox"
    theme: win.theme
    heading: qsTr("Pair a device")
    headingIcon: "link"
    width: Math.min(win.width - 60, 440)
    onOpened: { pinField.text = ""; deviceField.text = ""; pinField.forceActiveFocus() }
    function send() {
        if (pinField.text.trim().length !== 4) return
        app.pairDevice(pinField.text, deviceField.text)
        close()
    }
    ColumnLayout {
        width: parent.width
        spacing: 12
        Text {
            Layout.fillWidth: true; wrapMode: Text.WordWrap
            color: theme.onSurfaceVariant; font.pixelSize: 13
            text: qsTr("In Moonlight on the other device, pick this PC (or add it by its address). Moonlight shows a 4-digit PIN: type it here.")
        }
        KField {
            id: pinField
            theme: win.theme; Layout.fillWidth: true
            placeholderText: qsTr("PIN")
            inputMethodHints: Qt.ImhDigitsOnly
            validator: RegularExpressionValidator { regularExpression: /\d{0,4}/ }
            font.pixelSize: 22; font.letterSpacing: 6
            onAccepted: pairBox.send()
        }
        KField {
            id: deviceField
            theme: win.theme; Layout.fillWidth: true
            placeholderText: qsTr("Its name (Living room TV, Steam Deck...)")
            onAccepted: pairBox.send()
        }
        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            KButton { theme: win.theme; text: qsTr("Cancel"); onClicked: pairBox.close() }
            KButton { theme: win.theme; primary: true; enabled: pinField.text.length === 4; text: qsTr("Pair"); iconName: "link"; onClicked: pairBox.send() }
        }
    }
}
