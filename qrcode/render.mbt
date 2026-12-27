///|
/// Render the QR Code as a compact standalone SVG document using a single `<path>`.
///
/// `border` sets the quiet zone width in modules (ISO minimum is `4`).
pub fn QrCode::to_svg(
  self : QrCode,
  border~ : Int32 = 4,
  dark~ : String = "#19253d",
  light~ : String = "#ffffff",
) -> String {
  let b = if border < 0 { 0 } else { border }
  let total = self.size + b * 2
  let buf = StringBuilder()
  buf.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \{total} \{total}\" shape-rendering=\"crispEdges\" role=\"img\" aria-label=\"QR Code\">",
  )
  buf.write_string("<rect width=\"100%\" height=\"100%\" fill=\"\{light}\"/>")
  buf.write_string("<path fill=\"\{dark}\" d=\"")
  // Merge horizontal dark runs into single rectangles for compact SVG paths.
  for y in 0..<self.size {
    let mut x = 0
    while x < self.size {
      if self.get(x, y) {
        let start = x
        while x < self.size && self.get(x, y) {
          x += 1
        }
        let w = x - start
        buf.write_string("M\{start + b} \{y + b}h\{w}v1h-\{w}z")
      } else {
        x += 1
      }
    }
  }
  buf.write_string("\"/></svg>")
  buf.to_string()
}

///|
/// Render the QR Code using Unicode half-block characters (`█`, `▀`, `▄`, ` `)
/// for compact scannable display in terminals.
pub fn QrCode::to_terminal(self : QrCode, border~ : Int32 = 2) -> String {
  let b = if border < 0 { 0 } else { border }
  let total = self.size + b * 2
  let buf = StringBuilder()
  let mut y = -b
  while y < self.size + b {
    for x in -b..<(self.size + b) {
      let top = self.get(x, y)
      let bot = if y + 1 < self.size + b { self.get(x, y + 1) } else { false }
      // Invert light/dark assumption? No: dark modules = ink, light = background.
      // Use standard light-on-dark terminal block representation (light=█, dark=space)
      // when `invert` is false; here provide clean dark-module blocks:
      let ch = match (top, bot) {
        (true, true) => "█"
        (true, false) => "▀"
        (false, true) => "▄"
        (false, false) => " "
      }
      buf.write_string(ch)
    }
    if y + 2 < total - b {
      buf.write_char('\n')
    }
    y += 2
  }
  buf.to_string()
}

///|
/// Render the QR Code as plain ASCII (`##` for dark, `  ` for light) for testing/debugging.
pub fn QrCode::to_ascii(self : QrCode, border~ : Int32 = 2) -> String {
  let b = if border < 0 { 0 } else { border }
  let buf = StringBuilder()
  for y in -b..<(self.size + b) {
    for x in -b..<(self.size + b) {
      buf.write_string(if self.get(x, y) { "##" } else { "  " })
    }
    if y + 1 < self.size + b {
      buf.write_char('\n')
    }
  }
  buf.to_string()
}

///|
/// Convenience helper to encode `text` directly to an SVG string.
pub fn encode_svg(
  text : String,
  ec_level~ : EcLevel = Medium,
  border~ : Int32 = 4,
) -> String raise QrError {
  encode(text, ec_level~).to_svg(border~)
}
