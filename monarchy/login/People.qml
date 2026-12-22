import QtQuick

// Whose screen this is, and the keys to everyone else's. Shared by the login
// screen and the lock screen.
Column {
  id: people

  // [{ vt, user, name }], one per person with a login screen.
  property var entries: []
  property string user: ""
  property color color
  property color accent
  property string fontFamily

  readonly property var others: entries.filter(entry => entry.user !== user)
  readonly property string name: {
    const self = entries.find(entry => entry.user === user)
    return self ? self.name : user
  }

  spacing: 34

  PixelText {
    anchors.horizontalCenter: parent.horizontalCenter
    text: people.name
    unit: 4
    color: people.accent
    shaded: true
    fontFamily: people.fontFamily
  }

  component Label: PixelText {
    anchors.verticalCenter: parent.verticalCenter
    unit: 2
    color: people.color
    fontFamily: people.fontFamily
  }
  component Key: PixelKey {
    unit: 2
    color: people.accent
    fontFamily: people.fontFamily
  }

  Row {
    anchors.horizontalCenter: parent.horizontalCenter
    visible: people.others.length > 0
    spacing: 12

    Key { text: "Ctrl" }
    Label { text: "+" }
    Key { text: "Alt" }
    Label { text: "+" }

    Repeater {
      model: people.others

      Row {
        required property var modelData
        required property int index
        spacing: 12
        leftPadding: index > 0 ? 20 : 0

        Key { text: "F" + modelData.vt }
        Label { text: modelData.name }
      }
    }
  }
}
