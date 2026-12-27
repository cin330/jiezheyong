///|
/// Errors raised during DEFLATE decompression or ZIP archive parsing/building.
#derive(Eq, @debug.Debug)
pub suberror ArchiveError {
  InvalidPath(String)
  InvalidZip(String)
  UnsupportedMethod(Int32)
  CrcMismatch(String, UInt32, UInt32)
  SizeMismatch(String, Int32, Int32)
  DeflateError(String)
  DuplicateEntry(String)
}

///|
let len_base : FixedArray[Int32] = [
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83,
  99, 115, 131, 163, 195, 227, 258,
]

///|
let len_extra : FixedArray[Int32] = [
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5,
  5, 0,
]

///|
let dist_base : FixedArray[Int32] = [
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769,
  1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
]

///|
let dist_extra : FixedArray[Int32] = [
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11,
  12, 12, 13, 13,
]

///|
let cl_order : FixedArray[Int32] = [
  16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
]

///|
priv struct BitWriter {
  bytes : Array[Byte]
  mut acc : UInt32
  mut bits : Int32
}

///|
fn BitWriter::new() -> BitWriter {
  { bytes: [], acc: 0U, bits: 0, }
}

///|
fn BitWriter::write_lsb(self : BitWriter, value : Int32, width : Int32) -> Unit {
  self.acc = self.acc | (value.reinterpret_as_uint() << self.bits)
  self.bits += width
  while self.bits >= 8 {
    self.bytes.push((self.acc & 0xFFU).reinterpret_as_int().to_byte())
    self.acc = self.acc >> 8
    self.bits -= 8
  }
}

///|
fn BitWriter::write_msb(self : BitWriter, code : Int32, width : Int32) -> Unit {
  let mut rev = 0
  for i in 0..<width {
    if ((code >> (width - 1 - i)) & 1) != 0 {
      rev = rev | (1 << i)
    }
  }
  self.write_lsb(rev, width)
}

///|
fn BitWriter::finish(self : BitWriter) -> Bytes {
  if self.bits > 0 {
    self.bytes.push((self.acc & 0xFFU).reinterpret_as_int().to_byte())
    self.acc = 0U
    self.bits = 0
  }
  Bytes::from_array(self.bytes)
}

///|
fn write_fixed_litlen(bw : BitWriter, sym : Int32) -> Unit {
  if sym <= 143 {
    bw.write_msb(48 + sym, 8)
  } else if sym <= 255 {
    bw.write_msb(400 + (sym - 144), 9)
  } else if sym <= 279 {
    bw.write_msb(sym - 256, 7)
  } else {
    bw.write_msb(192 + (sym - 280), 8)
  }
}

///|
fn find_len_code(length : Int32) -> Int32 {
  if length == 258 {
    return 28
  }
  for i in 0..<28 {
    if length >= len_base[i] && length < len_base[i + 1] {
      return i
    }
  }
  28
}

///|
fn find_dist_code(distance : Int32) -> Int32 {
  for i in 0..<29 {
    if distance >= dist_base[i] && distance < dist_base[i + 1] {
      return i
    }
  }
  29
}

///|
fn hash3(data : BytesView, pos : Int32) -> Int32 {
  let h = (data[pos].to_int() << 10) ^
    (data[pos + 1].to_int() << 5) ^
    data[pos + 2].to_int()
  h & 0x7FFF
}

///|
/// Compress `data` using pure-MoonBit RFC 1951 DEFLATE (LZ77 hash-chain + Fixed Huffman).
pub fn deflate(data : BytesView) -> Bytes {
  let bw = BitWriter::new()
  // BFINAL = 1, BTYPE = 01 (Fixed Huffman).
  bw.write_lsb(1, 1)
  bw.write_lsb(1, 2)
  let n = data.length()
  if n == 0 {
    write_fixed_litlen(bw, 256)
    return bw.finish()
  }
  let head = FixedArray::make(32768, -1)
  let prev = FixedArray::make(n, -1)
  let mut pos = 0
  while pos < n {
    let mut best_len = 0
    let mut best_dist = 0
    if pos + 3 <= n {
      let h = hash3(data, pos)
      let mut cand = head[h]
      prev[pos] = cand
      head[h] = pos
      let mut steps = 0
      while cand >= 0 && steps < 32 {
        let dist = pos - cand
        if dist > 32768 {
          break
        }
        if data[cand] == data[pos] &&
          data[cand + 1] == data[pos + 1] &&
          data[cand + 2] == data[pos + 2] {
          let max_l = if n - pos < 258 { n - pos } else { 258 }
          let mut l = 3
          while l < max_l && data[cand + l] == data[pos + l] {
            l += 1
          }
          if l > best_len {
            best_len = l
            best_dist = dist
            if l == max_l {
              break
            }
          }
        }
        cand = prev[cand]
        steps += 1
      }
    }
    if best_len >= 3 {
      let lc = find_len_code(best_len)
      write_fixed_litlen(bw, 257 + lc)
      if len_extra[lc] > 0 {
        bw.write_lsb(best_len - len_base[lc], len_extra[lc])
      }
      let dc = find_dist_code(best_dist)
      bw.write_msb(dc, 5)
      if dist_extra[dc] > 0 {
        bw.write_lsb(best_dist - dist_base[dc], dist_extra[dc])
      }
      // Insert skipped positions into the hash chain for better compression.
      let end = pos + best_len
      let mut k = pos + 1
      while k < end && k + 3 <= n {
        let h = hash3(data, k)
        prev[k] = head[h]
        head[h] = k
        k += 1
      }
      pos = end
    } else {
      write_fixed_litlen(bw, data[pos].to_int())
      pos += 1
    }
  }
  write_fixed_litlen(bw, 256)
  bw.finish()
}

///|
priv struct BitReader {
  data : BytesView
  mut pos : Int32
  mut acc : UInt32
  mut bits : Int32
}

///|
fn BitReader::new(data : BytesView) -> BitReader {
  { data, pos: 0, acc: 0U, bits: 0, }
}

///|
fn BitReader::ensure(
  self : BitReader,
  count : Int32,
) -> Unit raise ArchiveError {
  while self.bits < count {
    guard self.pos < self.data.length() else {
      raise DeflateError("unexpected end of deflate stream")
    }
    self.acc = self.acc | (self.data[self.pos].to_uint() << self.bits)
    self.pos += 1
    self.bits += 8
  }
}

///|
fn BitReader::read_bits(
  self : BitReader,
  count : Int32,
) -> Int32 raise ArchiveError {
  if count == 0 {
    return 0
  }
  self.ensure(count)
  let mask = (1U << count) - 1U
  let val = (self.acc & mask).reinterpret_as_int()
  self.acc = self.acc >> count
  self.bits -= count
  val
}

///|
fn BitReader::align_byte(self : BitReader) -> Unit {
  let drop = self.bits % 8
  if drop > 0 {
    self.acc = self.acc >> drop
    self.bits -= drop
  }
}

///|
fn BitReader::read_u16_le(self : BitReader) -> Int32 raise ArchiveError {
  let lo = self.read_bits(8)
  let hi = self.read_bits(8)
  lo | (hi << 8)
}

///|
/// Canonical Huffman decoder using code-length counts and sorted symbol table.
priv struct HuffTree {
  counts : FixedArray[Int32]
  symbols : Array[Int32]
  max_bits : Int32
}

///|
fn HuffTree::from_lengths(
  lengths : Array[Int32],
) -> HuffTree raise ArchiveError {
  let counts = FixedArray::make(16, 0)
  let mut max_bits = 0
  for l in lengths {
    guard l >= 0 && l <= 15 else {
      raise DeflateError("invalid Huffman code length \{l}")
    }
    if l > 0 {
      counts[l] += 1
      if l > max_bits {
        max_bits = l
      }
    }
  }
  // Verify the code is not oversubscribed.
  let mut left = 1
  for bits in 1..<=15 {
    left = (left << 1) - counts[bits]
    guard left >= 0 else { raise DeflateError("oversubscribed Huffman tree") }
  }
  let offsets = FixedArray::make(16, 0)
  let mut sum = 0
  for bits in 1..<=15 {
    offsets[bits] = sum
    sum += counts[bits]
  }
  let symbols = Array::make(sum, 0)
  for sym in 0..<lengths.length() {
    let l = lengths[sym]
    if l > 0 {
      symbols[offsets[l]] = sym
      offsets[l] += 1
    }
  }
  { counts, symbols, max_bits, }
}

///|
fn HuffTree::decode(
  self : HuffTree,
  br : BitReader,
) -> Int32 raise ArchiveError {
  let mut code = 0
  let mut first = 0
  let mut index = 0
  for len in 1..<=self.max_bits {
    code = (code << 1) | br.read_bits(1)
    let count = self.counts[len]
    if code - count < first {
      return self.symbols[index + (code - first)]
    }
    index += count
    first = (first + count) << 1
  }
  raise DeflateError("invalid Huffman symbol in deflate stream")
}

///|
fn fixed_litlen_tree() -> HuffTree raise ArchiveError {
  let lens = Array::make(288, 0)
  for i in 0..<=143 {
    lens[i] = 8
  }
  for i in 144..<=255 {
    lens[i] = 9
  }
  for i in 256..<=279 {
    lens[i] = 7
  }
  for i in 280..<=287 {
    lens[i] = 8
  }
  HuffTree::from_lengths(lens)
}

///|
fn fixed_dist_tree() -> HuffTree raise ArchiveError {
  HuffTree::from_lengths(Array::make(32, 5))
}

///|
fn read_dynamic_trees(
  br : BitReader,
) -> (HuffTree, HuffTree) raise ArchiveError {
  let hlit = br.read_bits(5) + 257
  let hdist = br.read_bits(5) + 1
  let hclen = br.read_bits(4) + 4
  guard hlit <= 286 && hdist <= 30 else {
    raise DeflateError("invalid dynamic Huffman header counts")
  }
  let cl_lens = Array::make(19, 0)
  for i in 0..<hclen {
    cl_lens[cl_order[i]] = br.read_bits(3)
  }
  let cl_tree = HuffTree::from_lengths(cl_lens)
  let total = hlit + hdist
  let all_lens : Array[Int32] = []
  while all_lens.length() < total {
    let sym = cl_tree.decode(br)
    if sym < 16 {
      all_lens.push(sym)
    } else if sym == 16 {
      guard all_lens.length() > 0 else {
        raise DeflateError("repeat code 16 with no previous length")
      }
      let prev_len = all_lens[all_lens.length() - 1]
      let rep = br.read_bits(2) + 3
      for _ in 0..<rep {
        all_lens.push(prev_len)
      }
    } else if sym == 17 {
      let rep = br.read_bits(3) + 3
      for _ in 0..<rep {
        all_lens.push(0)
      }
    } else if sym == 18 {
      let rep = br.read_bits(7) + 11
      for _ in 0..<rep {
        all_lens.push(0)
      }
    } else {
      raise DeflateError("invalid code-length symbol \{sym}")
    }
  }
  guard all_lens.length() == total else {
    raise DeflateError("dynamic code lengths overflowed header count")
  }
  let lit_lens : Array[Int32] = []
  for i in 0..<hlit {
    lit_lens.push(all_lens[i])
  }
  let dist_lens : Array[Int32] = []
  for i in hlit..<total {
    dist_lens.push(all_lens[i])
  }
  (HuffTree::from_lengths(lit_lens), HuffTree::from_lengths(dist_lens))
}

///|
/// Decompress an RFC 1951 raw DEFLATE stream (supports Stored, Fixed, and Dynamic blocks).
pub fn inflate(
  data : BytesView,
  max_output~ : Int32 = 67108864,
) -> Bytes raise ArchiveError {
  let br = BitReader::new(data)
  let out : Array[Byte] = []
  let mut bfinal = 0
  while bfinal == 0 {
    bfinal = br.read_bits(1)
    let btype = br.read_bits(2)
    if btype == 0 {
      br.align_byte()
      let len = br.read_u16_le()
      let nlen = br.read_u16_le()
      guard (len ^ 0xFFFF) == nlen else {
        raise DeflateError("stored block LEN/NLEN mismatch")
      }
      guard out.length() + len <= max_output else {
        raise DeflateError("inflated output exceeds safety limit")
      }
      for _ in 0..<len {
        out.push(br.read_bits(8).to_byte())
      }
    } else if btype == 1 || btype == 2 {
      let (lit_tree, dist_tree) = if btype == 1 {
        (fixed_litlen_tree(), fixed_dist_tree())
      } else {
        read_dynamic_trees(br)
      }
      while true {
        let sym = lit_tree.decode(br)
        if sym < 256 {
          guard out.length() < max_output else {
            raise DeflateError("inflated output exceeds safety limit")
          }
          out.push(sym.to_byte())
        } else if sym == 256 {
          break
        } else {
          let lc = sym - 257
          guard lc >= 0 && lc < 29 else {
            raise DeflateError("invalid length symbol \{sym}")
          }
          let length = len_base[lc] + br.read_bits(len_extra[lc])
          let dc = dist_tree.decode(br)
          guard dc >= 0 && dc < 30 else {
            raise DeflateError("invalid distance symbol \{dc}")
          }
          let distance = dist_base[dc] + br.read_bits(dist_extra[dc])
          guard distance > 0 && distance <= out.length() else {
            raise DeflateError("back-reference distance out of range")
          }
          guard out.length() + length <= max_output else {
            raise DeflateError("inflated output exceeds safety limit")
          }
          for _ in 0..<length {
            let b = out[out.length() - distance]
            out.push(b)
          }
        }
      }
    } else {
      raise DeflateError("reserved deflate block type 3")
    }
  }
  Bytes::from_array(out)
}
