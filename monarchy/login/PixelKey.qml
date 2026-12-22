import QtQuick

// A keycap on the same grid: stepped corners, a lit top edge and a lip below.
Item {
  id: key

  property alias text: label.text
  property alias fontFamily: label.fontFamily
  property color color
  property real unit: 3

  readonly property real hue: color.hslHue < 0 ? 0 : color.hslHue
  readonly property real mid: Math.max(0.45, Math.min(0.72, color.hslLightness))
  readonly property color face: Qt.hsla(hue, color.hslSaturation * 0.65, Math.max(0.24, mid * 0.52), 1)
  readonly property color lip: Qt.hsla(hue, color.hslSaturation * 0.50, Math.max(0.12, mid * 0.26), 1)
  readonly property color lit: Qt.hsla(hue, color.hslSaturation, mid, 1)

  component Block: Rectangle { antialiasing: false }

  implicitWidth: Math.max(implicitHeight, label.implicitWidth + 8 * unit)
  implicitHeight: 15 * unit

  Block { x: key.unit; width: key.width - 2 * key.unit; height: key.height; color: key.lip }
  Block { y: key.unit; width: key.width; height: key.height - 2 * key.unit; color: key.lip }
  Block { x: key.unit; width: key.width - 2 * key.unit; height: key.height - 2 * key.unit; color: key.face }
  Block { y: key.unit; width: key.width; height: key.height - 4 * key.unit; color: key.face }
  Block { x: key.unit; width: key.width - 2 * key.unit; height: key.unit; color: key.lit }

  PixelText {
    id: label
    anchors.horizontalCenter: parent.horizontalCenter
    y: 3 * key.unit
    unit: key.unit
    color: Qt.hsla(key.hue, key.color.hslSaturation, 0.92, 1)
  }
}
