import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
KDialog {
    id: accounts
    objectName: "accounts"
    theme: win.theme
    heading: qsTr("Accounts")
    headingIcon: "user-round"
    width: Math.min(win.width - 60, 620)
    contentItem: ColumnLayout {
        spacing: 10
        Repeater {
            model: app.storesInfo.filter(s => s.inAccounts)
            Rectangle {
                required property var modelData
                Layout.fillWidth: true
                height: Math.max(78, accountRow.implicitHeight + 34)
                radius: 14
                color: theme.surfaceContainerHigh
                border.width: 1
                border.color: modelData.loggedIn ? Qt.alpha(modelData.color, 0.45) : theme.outlineVariant
                RowLayout {
                    id: accountRow
                    anchors.fill: parent
                    anchors.leftMargin: 14; anchors.rightMargin: 12
                    spacing: 14
                    // The store's logo on a soft tile of its colour.
                    Rectangle {
                        Layout.preferredWidth: 48; Layout.preferredHeight: 48
                        radius: 12
                        color: Qt.alpha(modelData.color, 0.16)
                        StoreIcon { anchors.centerIn: parent; size: 28; store: modelData.id; color: modelData.color }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Text { text: modelData.name; color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold }
                        Row {
                            spacing: 7
                            Layout.fillWidth: true
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 8; height: 8; radius: 4
                                color: modelData.problem || (modelData.loggedIn && app.signins[modelData.id] === "expired") ? theme.error
                                       : modelData.loggedIn ? "#6fd08c" : theme.outline
                            }
                            Text {
                                width: parent.parent.width - 15
                                wrapMode: Text.WordWrap; maximumLineCount: 2  // Battle.net's line is long: two lines, not cut short
                                elide: Text.ElideRight
                                font.pixelSize: 12
                                color: modelData.problem ? theme.error : theme.onSurfaceVariant
                            text: modelData.problem ? modelData.problem
                                  // keepalive.py found the session ran out: say so before Play does
                                  : modelData.loggedIn && app.signins[modelData.id] === "expired" ? qsTr("Signed out by %1: sign in again").arg(modelData.name)
                                  : modelData.loggedIn ? ("Connected" + (modelData.account ? " · " + modelData.account : ""))
                                  : modelData.id === "battlenet" ? qsTr("Install the Battle.net app from the library, or link your Blizzard account to list your games")
                                  : modelData.id === "xbox" ? (app.onWindows ? qsTr("Connect opens the Xbox app; games it installs show up here")
                                                                             : qsTr("Connect installs Nexus Launcher (unofficial) to sign in"))
                                  : qsTr("Not connected")
                            }
                        }
                        // Steam: every owned game (and Steam Family's) needs the account itself: a sign-in
                        // in Cornerplay, or a Web API key. Without either, only installed games are listed.
                        Text {
                            Layout.fillWidth: true
                            visible: modelData.id === "steam" && modelData.loggedIn
                            wrapMode: Text.WordWrap
                            font.pixelSize: 11
                            color: theme.outline
                            linkColor: theme.primary
                            text: app.steamWebLinked && app.steamWebExpired
                                  ? qsTr("Steam wants you to sign in again: until then Steam Family's games are missing. ")
                                    + "<a href=\"in\">" + qsTr("Sign in to Steam") + "</a>"
                                  : app.steamWebLinked
                                  ? qsTr("All your games and Steam Family's, from your Steam account%1. ").arg(app.steamWebAccount ? " (" + app.steamWebAccount + ")" : "")
                                    + "<a href=\"out\">" + qsTr("Sign out") + "</a>"
                                  : app.settingsMap.steam_api_key
                                  ? qsTr("All your games, through your Web API key. For Steam Family's games too, ")
                                    + "<a href=\"in\">" + qsTr("sign in to Steam") + "</a>."
                                  : qsTr("Showing the games installed on this PC. For every game on your account, ")
                                    + "<a href=\"in\">" + qsTr("sign in to Steam") + "</a>" + qsTr(" or ")
                                    + "<a href=\"key\">" + qsTr("add a Steam Web API key") + "</a>."
                            onLinkActivated: link => {
                                if (link === "in") app.steamWebLink()
                                else if (link === "out") app.steamWebUnlink()
                                else { accounts.close(); const p = win.needPrefs(); p.tab = 4; p.open() }
                            }
                            HoverHandler { cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
                        }
                    }
                    KButton {
                        theme: win.theme
                        visible: modelData.id === "battlenet" && typeof webLogin !== "undefined" && webLogin
                        text: app.blizzardLinked ? qsTr("Unlink account") : qsTr("Link account")
                        iconName: app.blizzardLinked ? "log-out" : "log-in"
                        onClicked: app.blizzardLinked ? app.blizzardUnlink() : app.blizzardLink()
                    }
                    KButton {
                        theme: win.theme
                        visible: modelData.loginKind === "paste" && modelData.loggedIn
                        text: qsTr("Sign out")
                        iconName: "log-out"
                        onClicked: app.logout(modelData.id)
                    }
                    KButton {
                        theme: win.theme
                        primary: !modelData.loggedIn
                        visible: !(modelData.loginKind === "paste" && modelData.loggedIn)
                        enabled: modelData.id === "gog" || !modelData.problem
                        // Xbox before it is set up: Connect installs Nexus Launcher (Linux) first.
                        text: modelData.id === "xbox" && !modelData.loggedIn ? qsTr("Connect")
                              : modelData.loginKind === "external" ? qsTr("Open") : qsTr("Sign in")
                        iconName: modelData.id === "xbox" && !modelData.loggedIn ? "log-in"
                                  : modelData.loginKind === "external" ? "external-link" : "log-in"
                        onClicked: app.loginBegin(modelData.id)
                    }
                }
            }
        }
        Text {
            Layout.fillWidth: true
            Layout.topMargin: 4
            wrapMode: Text.WordWrap
            color: theme.outline
            font.pixelSize: 12
            text: qsTr("Sign-ins happen in your browser or in the store's own client. Cornerplay never sees your passwords; it only keeps the session tokens the stores hand back.")
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Text {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: theme.outline
                font.pixelSize: 12
                text: app.settingsMap.keep_signed_in
                      ? qsTr("Cornerplay renews these sign-ins in the background every few hours, so a game never stops to ask for one.")
                      : qsTr("Background renewal of sign-ins is off (Settings > Games).")
            }
            KButton { theme: win.theme; text: qsTr("Check now"); iconName: "refresh-cw"; onClicked: app.refreshSignins() }
        }
    }
}
