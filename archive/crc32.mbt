///|
fn build_crc32_table() -> FixedArray[UInt32] {
  let table = FixedArray::make(256, 0U)
  for i in 0..<256 {
    let mut c = i.reinterpret_as_uint()
    for _ in 0..<8 {
      if (c & 1U) != 0U {
        c = 0xEDB88320U ^ (c >> 1)
      } else {
        c = c >> 1
      }
    }
    table[i] = c
  }
  table
}

///|
let crc32_table : FixedArray[UInt32] = build_crc32_table()

///|
/// Compute the IEEE 802.3 CRC-32 checksum of `data`.
pub fn crc32(data : BytesView) -> UInt32 {
  let mut c = 0xFFFFFFFFU
  for b in data {
    let idx = ((c ^ b.to_uint()) & 0xFFU).reinterpret_as_int()
    c = crc32_table[idx] ^ (c >> 8)
  }
  c ^ 0xFFFFFFFFU
}
