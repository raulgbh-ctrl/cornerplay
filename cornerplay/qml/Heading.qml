import QtQuick

// A section's heading, the same everywhere: condensed, tracked capitals, as over the library.
Text {
    property string face: ""   // a game's page: the lettering of its logo
    color: "#cfc6c6"
    font.pixelSize: 17; font.weight: Font.DemiBold; font.family: face || app.titleFamily
    font.capitalization: Font.AllUppercase; font.letterSpacing: 2
    Accessible.role: Accessible.Heading
    Accessible.name: text
}
