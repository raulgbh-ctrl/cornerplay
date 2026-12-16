import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
KDialog {
    id: tvPlayBox
    objectName: "tvPlayBox"
    theme: win.theme
    readonly property var t: app.tvPlay
    readonly property var devices: t.devices || []
    heading: qsTr("Play %1 on the TV").arg(t.title || "")
    headingIcon: "tv"
    width: Math.min(win.width - 60, 560)
    onClosed: app.closeTvPlay()
    ColumnLayout {
        width: parent.width
        spacing: 12
        RowLayout {
            visible: tvPlayBox.t.phase === "working"
            spacing: 12
            BusyIndicator { running: parent.visible; Layout.preferredWidth: 32; Layout.preferredHeight: 32 }
            Text { color: theme.onSurfaceVariant; font.pixelSize: 13; text: qsTr("Getting it ready to stream…") }
        }
        // Sunshine is what streams; without it there is nothing to connect to.
        ColumnLayout {
            visible: tvPlayBox.t.phase === "install"
            spacing: 8
            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurface; font.pixelSize: 13
                   text: qsTr("This PC needs Sunshine to stream games. Install it, then press Play on TV again.") }
            Text { visible: !!tvPlayBox.t.installCmd; Layout.fillWidth: true; wrapMode: Text.WrapAnywhere
                   font.family: "monospace"; font.pixelSize: 12; color: theme.primary; text: tvPlayBox.t.installCmd || "" }
            Text { visible: !!tvPlayBox.t.installNote; Layout.fillWidth: true; wrapMode: Text.WordWrap
                   font.pixelSize: 12; color: theme.outline; text: tvPlayBox.t.installNote || "" }
            RowLayout {
                spacing: 8
                KButton { visible: !!tvPlayBox.t.installCmd; theme: win.theme; text: qsTr("Copy the command"); iconName: "copy"
                          onClicked: app.copyText(tvPlayBox.t.installCmd) }
                KButton { theme: win.theme; text: qsTr("Try again"); iconName: "refresh-cw"; onClicked: app.playOnTv(tvPlayBox.t.key) }
            }
        }
        ColumnLayout {
            visible: tvPlayBox.t.phase === "error"
            spacing: 8
            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.error; font.pixelSize: 13
                   text: qsTr("It could not be set up: %1").arg(tvPlayBox.t.message || "") }
            KButton { theme: win.theme; text: qsTr("Try again"); iconName: "refresh-cw"; onClicked: app.playOnTv(tvPlayBox.t.key) }
        }
        // Ready: the game is in Moonlight's list. How to get there from the TV.
        ColumnLayout {
            visible: tvPlayBox.t.phase === "ready"
            spacing: 10
            RowLayout {
                Layout.fillWidth: true
                spacing: 16
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurface; font.pixelSize: 13
                           text: qsTr("1. On the TV, phone or tablet, open Moonlight.") }
                    Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurface; font.pixelSize: 13
                           text: qsTr("2. Pick %1. On the same network it shows up by itself; if it does not, add it by this address:").arg(tvPlayBox.t.host || qsTr("this PC")) }
                    Text { visible: (tvPlayBox.t.addresses || []).length > 0; color: theme.primary; font.pixelSize: 22; font.weight: Font.DemiBold
                           text: (tvPlayBox.t.addresses || []).join("   ") }
                    Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurface; font.pixelSize: 13
                           text: tvPlayBox.devices.length
                                 ? qsTr("3. Pick %1 in its list. Paired already: %2.").arg(tvPlayBox.t.title || "").arg(tvPlayBox.devices.map(d => d.name).join(", "))
                                 : qsTr("3. The first time, Moonlight shows a 4-digit PIN: type it below. Then pick %1 in its list.").arg(tvPlayBox.t.title || "") }
                }
                // A QR code to get Moonlight (phones and tablets), when qrencode is there to draw it.
                ColumnLayout {
                    visible: !!tvPlayBox.t.qr
                    spacing: 4
                    Rectangle {
                        Layout.preferredWidth: 132; Layout.preferredHeight: 132; radius: 10; color: "white"
                        Image { anchors.fill: parent; anchors.margins: 6; source: tvPlayBox.t.qr || ""; fillMode: Image.PreserveAspectFit; smooth: false }
                    }
                    Text { Layout.preferredWidth: 132; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                           color: theme.outline; font.pixelSize: 11; text: qsTr("No Moonlight yet? Scan to get it.") }
                }
            }
            RowLayout {
                spacing: 8
                KField { id: tvPin; theme: win.theme; Layout.preferredWidth: 110; placeholderText: qsTr("PIN"); inputMethodHints: Qt.ImhDigitsOnly
                         onAccepted: app.tvPair(tvPin.text, tvName.text) }
                KField { id: tvName; theme: win.theme; Layout.fillWidth: true; placeholderText: qsTr("Name it (Living room TV)") }
                KButton { theme: win.theme; primary: tvPlayBox.devices.length === 0; text: qsTr("Pair"); iconName: "link"
                          enabled: tvPin.text.length === 4; onClicked: { app.tvPair(tvPin.text, tvName.text); tvPin.text = "" } }
            }
            Text { visible: !tvPlayBox.t.qr; Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.outline; font.pixelSize: 12
                   text: qsTr("No Moonlight yet? Get it for the TV, phone or tablet at %1.").arg(tvPlayBox.t.moonlight || "moonlight-stream.org") }
        }
    }
}
