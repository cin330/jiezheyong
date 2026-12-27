///|
priv struct Grid {
  size : Int32
  modules : FixedArray[Bool]
  is_func : FixedArray[Bool]
}

///|
fn Grid::new(size : Int32) -> Grid {
  {
    size,
    modules: FixedArray::make(size * size, false),
    is_func: FixedArray::make(size * size, false),
  }
}

///|
fn Grid::set_func(self : Grid, x : Int32, y : Int32, dark : Bool) -> Unit {
  if x >= 0 && y >= 0 && x < self.size && y < self.size {
    let idx = y * self.size + x
    self.modules[idx] = dark
    self.is_func[idx] = true
  }
}

///|
fn Grid::place_finder(self : Grid, cx : Int32, cy : Int32) -> Unit {
  for dy in -4..<=4 {
    for dx in -4..<=4 {
      let dist = {
        let ax = if dx < 0 { -dx } else { dx }
        let ay = if dy < 0 { -dy } else { dy }
        if ax > ay {
          ax
        } else {
          ay
        }
      }
      let dark = dist != 2 && dist != 4
      self.set_func(cx + dx, cy + dy, dark)
    }
  }
}

///|
fn Grid::place_alignment(self : Grid, cx : Int32, cy : Int32) -> Unit {
  for dy in -2..<=2 {
    for dx in -2..<=2 {
      let ax = if dx < 0 { -dx } else { dx }
      let ay = if dy < 0 { -dy } else { dy }
      let dist = if ax > ay { ax } else { ay }
      self.set_func(cx + dx, cy + dy, dist != 1)
    }
  }
}

///|
fn Grid::place_function_patterns(self : Grid, version : Int32) -> Unit {
  let s = self.size
  // Timing patterns across row 6 and column 6.
  for i in 0..<s {
    self.set_func(i, 6, i % 2 == 0)
    self.set_func(6, i, i % 2 == 0)
  }
  // Three 7x7 finder patterns with white separators.
  self.place_finder(3, 3)
  self.place_finder(s - 4, 3)
  self.place_finder(3, s - 4)
  // Alignment patterns (skipping the three finder corners).
  let centers = alignment_centers(version)
  let last = centers.length() - 1
  for yi in 0..<centers.length() {
    for xi in 0..<centers.length() {
      let is_corner = (xi == 0 && yi == 0) ||
        (xi == last && yi == 0) ||
        (xi == 0 && yi == last)
      if !is_corner {
        self.place_alignment(centers[xi], centers[yi])
      }
    }
  }
  // Reserve format info strips (actual bits written after masking).
  for i in 0..<=8 {
    if i != 6 {
      self.set_func(i, 8, false)
      self.set_func(8, i, false)
    }
  }
  for i in (s - 8)..<s {
    self.set_func(i, 8, false)
  }
  for i in (s - 7)..<s {
    self.set_func(8, i, false)
  }
  // Fixed dark module at (8, 4 * version + 9) == (8, size - 8).
  self.set_func(8, s - 8, true)
  // Version info 6x3 / 3x6 blocks for versions >= 7.
  if version >= 7 {
    let bits = version_info_bits(version)
    for i in 0..<18 {
      let dark = ((bits >> i) & 1) != 0
      let a = s - 11 + i % 3
      let b = i / 3
      self.set_func(a, b, dark)
      self.set_func(b, a, dark)
    }
  }
}

///|
fn Grid::place_codewords(self : Grid, codewords : Array[Int32]) -> Unit {
  let s = self.size
  let total_bits = codewords.length() * 8
  let mut bit_idx = 0
  let mut right = s - 1
  let mut upward = true
  while right >= 1 {
    if right == 6 {
      right -= 1
    }
    for step in 0..<s {
      let y = if upward { s - 1 - step } else { step }
      for dx in 0..<2 {
        let x = right - dx
        let idx = y * s + x
        if !self.is_func[idx] {
          let dark = if bit_idx < total_bits {
            let cw = codewords[bit_idx / 8]
            ((cw >> (7 - bit_idx % 8)) & 1) != 0
          } else {
            false
          }
          self.modules[idx] = dark
          bit_idx += 1
        }
      }
    }
    upward = !upward
    right -= 2
  }
}

///|
fn mask_bit(mask : Int32, x : Int32, y : Int32) -> Bool {
  match mask {
    0 => (x + y) % 2 == 0
    1 => y % 2 == 0
    2 => x % 3 == 0
    3 => (x + y) % 3 == 0
    4 => (y / 2 + x / 3) % 2 == 0
    5 => x * y % 2 + x * y % 3 == 0
    6 => (x * y % 2 + x * y % 3) % 2 == 0
    7 => ((x + y) % 2 + x * y % 3) % 2 == 0
    _ => false
  }
}

///|
fn write_format_bits(
  modules : FixedArray[Bool],
  size : Int32,
  ec_level : EcLevel,
  mask : Int32,
) -> Unit {
  let bits = format_info_bits(ec_level, mask)
  let bit = fn(pos : Int32) -> Bool { ((bits >> pos) & 1) != 0 }
  // Top-left horizontal strip (row 8): bits 14..7 at cols 0..5, 7, 8.
  let tl_cols = [0, 1, 2, 3, 4, 5, 7, 8]
  for i in 0..<8 {
    modules[8 * size + tl_cols[i]] = bit(14 - i)
  }
  // Top-left vertical strip (col 8): bits 6..0 at rows 7, 5..0.
  let tl_rows = [7, 5, 4, 3, 2, 1, 0]
  for i in 0..<7 {
    modules[tl_rows[i] * size + 8] = bit(6 - i)
  }
  // Bottom-left vertical strip (col 8): bits 14..8 at rows size-1..size-7.
  for i in 0..<7 {
    modules[(size - 1 - i) * size + 8] = bit(14 - i)
  }
  // Top-right horizontal strip (row 8): bits 7..0 at cols size-8..size-1.
  for i in 0..<8 {
    modules[8 * size + (size - 8 + i)] = bit(7 - i)
  }
}

///|
/// Evaluate ISO/IEC 18004 Section 8.8.2 four-rule mask penalty score.
fn evaluate_penalty(modules : FixedArray[Bool], size : Int32) -> Int32 {
  let mut score = 0
  // Rule 1: 5+ consecutive same-color modules in rows and columns.
  for y in 0..<size {
    let mut run_color = modules[y * size]
    let mut run_len = 1
    for x in 1..<size {
      let c = modules[y * size + x]
      if c == run_color {
        run_len += 1
      } else {
        if run_len >= 5 {
          score += 3 + (run_len - 5)
        }
        run_color = c
        run_len = 1
      }
    }
    if run_len >= 5 {
      score += 3 + (run_len - 5)
    }
  }
  for x in 0..<size {
    let mut run_color = modules[x]
    let mut run_len = 1
    for y in 1..<size {
      let c = modules[y * size + x]
      if c == run_color {
        run_len += 1
      } else {
        if run_len >= 5 {
          score += 3 + (run_len - 5)
        }
        run_color = c
        run_len = 1
      }
    }
    if run_len >= 5 {
      score += 3 + (run_len - 5)
    }
  }
  // Rule 2: 2x2 same-color blocks (+3 each).
  for y in 0..<(size - 1) {
    for x in 0..<(size - 1) {
      let c = modules[y * size + x]
      if c == modules[y * size + x + 1] &&
        c == modules[(y + 1) * size + x] &&
        c == modules[(y + 1) * size + x + 1] {
        score += 3
      }
    }
  }
  // Rule 3: Finder-like 1:1:3:1:1 patterns with 4 light modules on either side (+40 each).
  for y in 0..<size {
    for x in 0..<(size - 10) {
      let row = y * size + x
      let p1 = modules[row] &&
        !modules[row + 1] &&
        modules[row + 2] &&
        modules[row + 3] &&
        modules[row + 4] &&
        !modules[row + 5] &&
        modules[row + 6] &&
        !modules[row + 7] &&
        !modules[row + 8] &&
        !modules[row + 9] &&
        !modules[row + 10]
      let p2 = !modules[row] &&
        !modules[row + 1] &&
        !modules[row + 2] &&
        !modules[row + 3] &&
        modules[row + 4] &&
        !modules[row + 5] &&
        modules[row + 6] &&
        modules[row + 7] &&
        modules[row + 8] &&
        !modules[row + 9] &&
        modules[row + 10]
      if p1 || p2 {
        score += 40
      }
    }
  }
  for x in 0..<size {
    for y in 0..<(size - 10) {
      let p1 = modules[y * size + x] &&
        !modules[(y + 1) * size + x] &&
        modules[(y + 2) * size + x] &&
        modules[(y + 3) * size + x] &&
        modules[(y + 4) * size + x] &&
        !modules[(y + 5) * size + x] &&
        modules[(y + 6) * size + x] &&
        !modules[(y + 7) * size + x] &&
        !modules[(y + 8) * size + x] &&
        !modules[(y + 9) * size + x] &&
        !modules[(y + 10) * size + x]
      let p2 = !modules[y * size + x] &&
        !modules[(y + 1) * size + x] &&
        !modules[(y + 2) * size + x] &&
        !modules[(y + 3) * size + x] &&
        modules[(y + 4) * size + x] &&
        !modules[(y + 5) * size + x] &&
        modules[(y + 6) * size + x] &&
        modules[(y + 7) * size + x] &&
        modules[(y + 8) * size + x] &&
        !modules[(y + 9) * size + x] &&
        modules[(y + 10) * size + x]
      if p1 || p2 {
        score += 40
      }
    }
  }
  // Rule 4: Deviation from 50% dark modules in 5% steps (+10 each).
  let mut dark = 0
  for m in modules {
    if m {
      dark += 1
    }
  }
  let total = size * size
  let diff = dark * 20 - total * 10
  let abs_diff = if diff < 0 { -diff } else { diff }
  let k = abs_diff / total
  score + k * 10
}

///|
fn apply_mask(
  grid : Grid,
  ec_level : EcLevel,
  mask : Int32,
) -> FixedArray[Bool] {
  let s = grid.size
  let out = FixedArray::make(s * s, false)
  for y in 0..<s {
    for x in 0..<s {
      let idx = y * s + x
      let dark = grid.modules[idx]
      out[idx] = if grid.is_func[idx] {
        dark
      } else if mask_bit(mask, x, y) {
        !dark
      } else {
        dark
      }
    }
  }
  write_format_bits(out, s, ec_level, mask)
  out
}

///|
fn build_matrix_with_mask(
  version : Int32,
  ec_level : EcLevel,
  mode : Mode,
  codewords : Array[Int32],
  mask : Int32,
) -> QrCode {
  let size = 17 + 4 * version
  let grid = Grid::new(size)
  grid.place_function_patterns(version)
  grid.place_codewords(codewords)
  let modules = apply_mask(grid, ec_level, mask)
  let penalty = evaluate_penalty(modules, size)
  { version, size, ec_level, mode, mask, penalty, modules, }
}

///|
fn build_best_matrix(
  version : Int32,
  ec_level : EcLevel,
  mode : Mode,
  codewords : Array[Int32],
) -> QrCode {
  let size = 17 + 4 * version
  let grid = Grid::new(size)
  grid.place_function_patterns(version)
  grid.place_codewords(codewords)
  let mut best_mask = 0
  let mut best_modules = apply_mask(grid, ec_level, 0)
  let mut best_penalty = evaluate_penalty(best_modules, size)
  for m in 1..<8 {
    let candidate = apply_mask(grid, ec_level, m)
    let p = evaluate_penalty(candidate, size)
    if p < best_penalty {
      best_penalty = p
      best_mask = m
      best_modules = candidate
    }
  }
  {
    version,
    size,
    ec_level,
    mode,
    mask: best_mask,
    penalty: best_penalty,
    modules: best_modules,
  }
}

///|
/// Count total non-function (data + EC + remainder) module slots for `version`.
pub fn available_data_modules(version : Int32) -> Int32 raise QrError {
  guard version >= 1 && version <= MaxVersion else {
    raise InvalidVersion(version)
  }
  let size = 17 + 4 * version
  let grid = Grid::new(size)
  grid.place_function_patterns(version)
  let mut count = 0
  for used in grid.is_func {
    if !used {
      count += 1
    }
  }
  count
}

///|
/// Verify structural integrity of a generated `QrCode` (finder corners, timing
/// strips, fixed dark module, both BCH format copies, and version BCH copies).
pub fn QrCode::verify(self : QrCode) -> Unit raise QrError {
  let s = self.size
  // Check dark module at (8, size - 8).
  guard self.get(8, s - 8) else {
    raise MalformedMatrix("fixed dark module is light")
  }
  // Check timing strips between finder separators.
  for i in 8..<(s - 8) {
    let expected = i % 2 == 0
    guard self.get(i, 6) == expected && self.get(6, i) == expected else {
      raise MalformedMatrix("timing pattern mismatch")
    }
  }
  // Check all three finder centers (3x3 solid dark core).
  for center in [(3, 3), (s - 4, 3), (3, s - 4)] {
    let (cx, cy) = center
    for dy in -1..<=1 {
      for dx in -1..<=1 {
        guard self.get(cx + dx, cy + dy) else {
          raise MalformedMatrix("finder core damaged")
        }
      }
    }
  }
  // Extract both format copies and verify BCH(15, 5) syndrome and equality.
  let tl_cols = [0, 1, 2, 3, 4, 5, 7, 8]
  let tl_rows = [7, 5, 4, 3, 2, 1, 0]
  let mut fmt1 = 0
  for i in 0..<8 {
    fmt1 = (fmt1 << 1) | (if self.get(tl_cols[i], 8) { 1 } else { 0 })
  }
  for i in 0..<7 {
    fmt1 = (fmt1 << 1) | (if self.get(8, tl_rows[i]) { 1 } else { 0 })
  }
  let mut fmt2 = 0
  for i in 0..<7 {
    fmt2 = (fmt2 << 1) | (if self.get(8, s - 1 - i) { 1 } else { 0 })
  }
  for i in 0..<8 {
    fmt2 = (fmt2 << 1) | (if self.get(s - 8 + i, 8) { 1 } else { 0 })
  }
  guard fmt1 == fmt2 && verify_format_bits(fmt1) else {
    raise MalformedMatrix("format BCH check failed")
  }
  // Verify version BCH(18, 6) copies for versions >= 7.
  if self.version >= 7 {
    let mut ver1 = 0
    let mut ver2 = 0
    for i = 17; i >= 0; i = i - 1 {
      let a = s - 11 + i % 3
      let b = i / 3
      ver1 = (ver1 << 1) | (if self.get(a, b) { 1 } else { 0 })
      ver2 = (ver2 << 1) | (if self.get(b, a) { 1 } else { 0 })
    }
    guard ver1 == ver2 && verify_version_bits(ver1) else {
      raise MalformedMatrix("version BCH check failed")
    }
  }
  // Extract unmasked codewords and verify every Reed-Solomon block has zero syndrome.
  let grid = Grid::new(s)
  grid.place_function_patterns(self.version)
  let spec = ec_spec(self.version, self.ec_level)
  let total_cw = spec.total_codewords()
  let raw : Array[Int32] = []
  let mut cur = 0
  let mut bit_in_byte = 0
  let mut right = s - 1
  let mut upward = true
  while right >= 1 && raw.length() < total_cw {
    if right == 6 {
      right -= 1
    }
    for step in 0..<s {
      let y = if upward { s - 1 - step } else { step }
      for dx in 0..<2 {
        let x = right - dx
        let idx = y * s + x
        if !grid.is_func[idx] && raw.length() < total_cw {
          let raw_bit = self.get(x, y) != mask_bit(self.mask, x, y)
          cur = (cur << 1) | (if raw_bit { 1 } else { 0 })
          bit_in_byte += 1
          if bit_in_byte == 8 {
            raw.push(cur)
            cur = 0
            bit_in_byte = 0
          }
        }
      }
    }
    upward = !upward
    right -= 2
  }
  guard raw.length() == total_cw else {
    raise MalformedMatrix("extracted codeword count mismatch")
  }
  // De-interleave blocks and check RS remainder == 0 for each block.
  let num_blocks = spec.g1_blocks + spec.g2_blocks
  let data_blocks : Array[Array[Int32]] = []
  for _ in 0..<num_blocks {
    data_blocks.push([])
  }
  let max_data = if spec.g2_blocks > 0 { spec.g2_data } else { spec.g1_data }
  let mut pos = 0
  for col in 0..<max_data {
    for b in 0..<num_blocks {
      let limit = if b < spec.g1_blocks { spec.g1_data } else { spec.g2_data }
      if col < limit {
        data_blocks[b].push(raw[pos])
        pos += 1
      }
    }
  }
  let ec_blocks : Array[Array[Int32]] = []
  for _ in 0..<num_blocks {
    ec_blocks.push([])
  }
  for _ in 0..<spec.ec_per_block {
    for b in 0..<num_blocks {
      ec_blocks[b].push(raw[pos])
      pos += 1
    }
  }
  for b in 0..<num_blocks {
    let expected_ec = rs_compute_ec(data_blocks[b], spec.ec_per_block)
    guard expected_ec == ec_blocks[b] else {
      raise MalformedMatrix("Reed-Solomon block verification failed")
    }
  }
}
