import QtQuick

// The time in the wordmark's lettering: digits on the same 19-row grid as
// Omarchy's Logo.qml, in its five shaded bands, so it stands where the logo
// does at the logo's size.
Item {
  id: clock

  property color color
  property real unit: 10
  property string text: "00:00"

  readonly property int rows: 19
  readonly property var glyphs: ({
    "0": [".######.", "########", "###..###*13", "########", ".######."],
    "1": ["...###..", "..####..", ".#####..", "...###..*12", ".#######*2"],
    "2": [".######.", "########", "###..###*2", ".....###*3", "....####", "...####.", "..####..", ".####...", "####....", "###.....*3", "########*2"],
    "3": [".######.", "########", "###..###*2", ".....###*3", "..#####.*2", ".....###*4", "###..###*2", "########", ".######."],
    "4": ["###..###*8", "########*2", ".....###*7"],
    "5": ["########*2", "###.....*4", "#######.", "########", ".....###*5", "###..###*2", "########", ".######."],
    "6": [".######.", "########", "###..###*2", "###.....*3", "#######.", "########", "###..###*6", "########", ".######."],
    "7": ["########*2", ".....###*4", "....###.*4", "...###..*7"],
    "8": [".######.", "########", "###..###*5", ".######.*2", "###..###*6", "########", ".######."],
    "9": [".######.", "########", "###..###*6", "########", ".#######", ".....###*3", "###..###*2", "########", ".######."],
    ":": ["...*4", "###*3", "...*4", "###*3", "...*3"]
  })

  readonly property var bands: {
    const h = color.hslHue < 0 ? 0 : color.hslHue
    const l = color.hslLightness
    const s = color.hslSaturation
    const mid = Math.max(0.45, Math.min(0.72, l))
    return [
      { end: 5, color: Qt.hsla(h, s, Math.min(0.92, mid + (1 - mid) * 0.62), 1) },
      { end: 7, color: Qt.hsla(h, s, Math.min(0.84, mid + (1 - mid) * 0.30), 1) },
      { end: 11, color: Qt.hsla(h, s, mid, 1) },
      { end: 14, color: Qt.hsla(h, s * 0.65, Math.max(0.28, mid * 0.66), 1) },
      { end: 19, color: Qt.hsla(h, s * 0.50, Math.max(0.18, mid * 0.38), 1) }
    ]
  }

  function bandAt(row) {
    for (let i = 0; i < bands.length; i++) if (row < bands[i].end) return i
    return bands.length - 1
  }

  readonly property var cells: {
    const out = []
    let left = 0
    for (const character of text) {
      const glyph = glyphs[character]
      if (!glyph) continue
      let row = 1
      let width = 0
      for (const line of glyph) {
        const [pattern, repeat] = line.split("*")
        width = pattern.length
        for (let end = row + Number(repeat || 1); row < end; row++) {
          const run = /#+/g
          for (let hit = run.exec(pattern); hit; hit = run.exec(pattern)) {
            out.push({ x: left + hit.index, y: row, w: hit[0].length, band: bandAt(row) })
          }
        }
      }
      left += width + 1
    }
    return { runs: out, columns: Math.max(0, left - 1) }
  }

  width: cells.columns * unit
  height: rows * unit

  Repeater {
    model: clock.cells.runs

    Rectangle {
      required property var modelData
      x: modelData.x * clock.unit
      y: modelData.y * clock.unit
      width: modelData.w * clock.unit
      height: clock.unit
      antialiasing: false
      color: clock.bands[modelData.band].color
    }
  }
}
