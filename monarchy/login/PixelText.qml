import QtQuick

// Text in the wordmark's manner: capitals with two-cell stems on a 7-row grid.
// With `shaded`, in Logo.qml's five bands. Anything the alphabet lacks turns
// the whole text over to the ordinary font rather than dropping a letter.
Item {
  id: root

  property string text
  property color color
  property real unit: 3
  property bool shaded: false
  property string fontFamily

  readonly property var glyphs: ({
    "A": [".####.", "##..##*2", "######", "##..##*3"],
    "B": ["#####.", "##..##*2", "#####.", "##..##*2", "#####."],
    "C": [".####.", "##..##", "##....*3", "##..##", ".####."],
    "D": ["#####.", "##..##*5", "#####."],
    "E": ["######", "##....*2", "#####.", "##....*2", "######"],
    "F": ["######", "##....*2", "#####.", "##....*3"],
    "G": [".####.", "##..##", "##....", "##.###", "##..##*2", ".####."],
    "H": ["##..##*3", "######", "##..##*3"],
    "I": ["####", ".##.*5", "####"],
    "J": ["....##*5", "##..##", ".####."],
    "K": ["##..##", "##.##.", "####..", "###...", "####..", "##.##.", "##..##"],
    "L": ["##....*6", "######"],
    "M": ["##...##", "###.###", "#######", "##.#.##", "##...##*3"],
    "N": ["##..##", "###.##", "######", "##.###", "##..##*3"],
    "O": [".####.", "##..##*5", ".####."],
    "P": ["#####.", "##..##*2", "#####.", "##....*3"],
    "Q": [".####.", "##..##*4", "##.##.", ".##.##"],
    "R": ["#####.", "##..##*2", "#####.", "####..", "##.##.", "##..##"],
    "S": [".####.", "##..##", "##....", ".####.", "....##", "##..##", ".####."],
    "T": ["######", "..##..*6"],
    "U": ["##..##*6", ".####."],
    "V": ["##..##*5", ".####.", "..##.."],
    "W": ["##...##*3", "##.#.##", "#######", "###.###", "##...##"],
    "X": ["##..##*2", ".####.", "..##..", ".####.", "##..##*2"],
    "Y": ["##..##*3", ".####.", "..##..*3"],
    "Z": ["######", "....##", "...##.", "..##..", ".##...", "##....", "######"],
    "0": [".####.", "##..##", "##.###", "######", "###.##", "##..##", ".####."],
    "1": ["..##..", ".###..", "..##..*4", "######"],
    "2": [".####.", "##..##", "....##", "...##.", "..##..", ".##...", "######"],
    "3": [".####.", "##..##", "....##", "..###.", "....##", "##..##", ".####."],
    "4": ["...###", "..####", ".##.##", "##..##", "######", "....##*2"],
    "5": ["######", "##....", "#####.", "....##*2", "##..##", ".####."],
    "6": [".####.", "##....*2", "#####.", "##..##*2", ".####."],
    "7": ["######", "....##", "...##.", "..##..*4"],
    "8": [".####.", "##..##*2", ".####.", "##..##*2", ".####."],
    "9": [".####.", "##..##*2", ".#####", "....##*2", ".####."],
    "+": ["......", "..##..*2", "######", "..##..*2", "......"],
    "-": ["....*3", "####", "....*3"],
    ".": ["..*5", "##*2"],
    ",": ["..*4", "##*2", "#."],
    ":": ["..", "##*2", "..", "##*2", ".."],
    "'": ["##*2", "#.", "..*4"],
    "(": [".##", "##.*5", ".##"],
    ")": ["##.", ".##*5", "##."],
    "!": ["##*5", "..", "##"],
    " ": ["...*7"]
  })
  // Marks over a letter, in the two rows above it.
  readonly property var marks: ({
    "\u0300": [".##...", "..##.."],
    "\u0301": ["...##.", "..##.."],
    "\u0302": ["..##..", ".#..#."],
    "\u0303": [".##.#.", ".#.##."],
    "\u0304": [".####."],
    "\u0308": [".#..#."]
  })

  readonly property var bands: {
    const h = color.hslHue < 0 ? 0 : color.hslHue
    const s = color.hslSaturation
    const mid = Math.max(0.45, Math.min(0.72, color.hslLightness))
    return [
      Qt.hsla(h, s, Math.min(0.92, mid + (1 - mid) * 0.62), 1),
      Qt.hsla(h, s, Math.min(0.84, mid + (1 - mid) * 0.30), 1),
      Qt.hsla(h, s, mid, 1)
    ]
  }
  function shade(row) { return bands[row < 2 ? 0 : row < 4 ? 1 : 2] }

  readonly property var cells: {
    const runs = []
    let left = 0
    let width = 0
    const draw = (lines, top) => {
      let row = top
      for (const line of lines) {
        const [pattern, repeat] = line.split("*")
        width = pattern.length
        for (let end = row + Number(repeat || 1); row < end; row++) {
          const run = /#+/g
          for (let hit = run.exec(pattern); hit; hit = run.exec(pattern)) {
            runs.push({ x: left + hit.index, y: row, w: hit[0].length })
          }
        }
      }
    }
    for (const character of text.normalize("NFD").toUpperCase()) {
      if (marks[character] && left > 0) {
        left -= width + 1
        const kept = width
        draw(marks[character], -1 - marks[character].length)
        width = kept
      } else if (glyphs[character]) {
        draw(glyphs[character], 0)
      } else {
        return null
      }
      left += width + 1
    }
    return { runs: runs, columns: Math.max(0, left - 1) }
  }

  implicitWidth: cells ? cells.columns * unit : plain.implicitWidth
  implicitHeight: 7 * unit

  Repeater {
    model: root.cells ? root.cells.runs : []

    Rectangle {
      required property var modelData
      x: modelData.x * root.unit
      y: modelData.y * root.unit
      width: modelData.w * root.unit
      height: root.unit
      antialiasing: false
      color: root.shaded ? root.shade(modelData.y) : root.color
    }
  }

  Text {
    id: plain
    visible: !root.cells
    anchors.verticalCenter: parent.verticalCenter
    text: root.text
    textFormat: Text.PlainText
    color: root.color
    font.family: root.fontFamily
    font.pixelSize: 8 * root.unit
  }
}
