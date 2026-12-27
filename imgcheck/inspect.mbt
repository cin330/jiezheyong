///|
/// Inspect and validate raw PNG or JPEG bytes against structural rules and safety limits.
pub fn inspect(
  data : Bytes,
  limits~ : CheckLimits = CheckLimits::default(),
) -> ImageInfo raise ImageError {
  guard data.length() > 0 else { raise EmptyData }
  guard data.length() <= limits.max_bytes else {
    raise TooLarge(data.length(), limits.max_bytes)
  }
  if data.length() >= 8 && data.has_prefix(b"\x89PNG\r\n\x1a\n") {
    inspect_png(data, limits~)
  } else if data.length() >= 3 && data.has_prefix(b"\xff\xd8\xff") {
    inspect_jpeg(data, limits~)
  } else {
    raise UnknownSignature
  }
}
