import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
KDialog {
    id: addBox
    objectName: "addBox"
    theme: win.theme
    heading: qsTr("Add games")
    headingIcon: "plus"
    property string exe: ""
    property string importStore: "epic"
    property int heroic: 0
    property int lutris: 0
    property int bottles: 0
    function show() { exe = ""; addName.text = ""; addArgs.text = ""; heroic = app.heroicCount(); lutris = app.lutrisCount(); bottles = app.bottlesCount(); open() }
    width: Math.min(win.width - 60, 620)
    contentItem: ColumnLayout {
        spacing: 16
        // 1. any program
        Text { text: qsTr("A game or app on this PC"); color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold }
        Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
               text: qsTr("A Windows program (.exe) runs through Proton in its own prefix; a Linux program runs as it is. It gets covers, playtime, Options and TV mode like any other game.") }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            KField { Layout.fillWidth: true; theme: win.theme; readOnly: true; placeholderText: qsTr("No program chosen")
                     text: addBox.exe ? decodeURIComponent(addBox.exe.replace("file://", "")) : "" }
            KButton { theme: win.theme; text: qsTr("Choose…"); iconName: "folder-open"; onClicked: addExe.open() }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            KField { id: addName; Layout.fillWidth: true; theme: win.theme; placeholderText: qsTr("Name (optional: taken from the file)") }
            KField { id: addArgs; Layout.preferredWidth: 180; theme: win.theme; placeholderText: qsTr("Arguments") }
            KButton { theme: win.theme; primary: true; text: qsTr("Add"); enabled: addBox.exe !== ""
                      onClicked: { app.addGame(addBox.exe, addName.text, addArgs.text); addBox.close() } }
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: theme.outlineVariant }
        // 2. already installed
        Text { text: qsTr("Games you already installed"); color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                   text: qsTr("GOG games: pick the folder they are in (or one game's folder); every GOG game there is found.") }
            KButton { theme: win.theme; text: qsTr("Choose folder…"); iconName: "folder-open"; onClicked: importDir.open() }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            KCombo { id: impStore; theme: win.theme; Layout.preferredWidth: 130
                     model: [{ label: qsTr("Epic"), value: "epic" }, { label: qsTr("Amazon"), value: "amazon" }]
                     onActivated: addBox.importStore = currentValue }
            KCombo { id: impGame; theme: win.theme; Layout.fillWidth: true
                     model: app.ownedNotInstalled(addBox.importStore).map(g => ({ label: g.title, value: g.id })) }
            KButton { theme: win.theme; text: qsTr("Its folder…"); iconName: "folder-open"; enabled: impGame.count > 0; onClicked: importGameDir.open() }
        }
        // 3. Heroic
        RowLayout {
            visible: addBox.heroic > 0
            Layout.fillWidth: true
            spacing: 8
            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                   text: qsTr("Heroic has ") + addBox.heroic + qsTr(" installed game") + (addBox.heroic === 1 ? "" : "s") + qsTr(". Bring them in (nothing is copied or downloaded).") }
            KButton { theme: win.theme; primary: true; text: qsTr("Import from Heroic"); onClicked: { app.importHeroic(); addBox.close() } }
        }
        // 4. Lutris: its games start through Lutris (its runners and wine builds stay in charge)
        RowLayout {
            visible: addBox.lutris > 0
            Layout.fillWidth: true
            spacing: 8
            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                   text: qsTr("Lutris has %1 installed games that are not here yet. Add them: they start through Lutris, with its own settings.").arg(addBox.lutris) }
            KButton { theme: win.theme; primary: true; text: qsTr("Import from Lutris"); onClicked: { app.importLutris(); addBox.close() } }
        }
        // 5. Bottles: its programs start through bottles-cli (the bottle keeps its runner and DLLs)
        RowLayout {
            visible: addBox.bottles > 0
            Layout.fillWidth: true
            spacing: 8
            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                   text: qsTr("Bottles has %1 programs that are not here yet. Add them: they start in their bottle, with its own settings.").arg(addBox.bottles) }
            KButton { theme: win.theme; primary: true; text: qsTr("Import from Bottles"); onClicked: { app.importBottles(); addBox.close() } }
        }
    }
FileDialog {
    id: addExe
    title: qsTr("Which program?")
    onAccepted: { addBox.exe = selectedFile.toString(); if (!addName.text) addName.text = "" }
FolderDialog {
    id: importDir
    title: qsTr("Which folder are the GOG games in?")
    onAccepted: { app.importFolder(selectedFolder.toString()); addBox.close() }
FolderDialog {
    id: importGameDir
    title: qsTr("Where is the game installed?")
    onAccepted: { app.importGame(addBox.importStore, impGame.currentValue, selectedFolder.toString()); addBox.close() }
}
}
}
}
