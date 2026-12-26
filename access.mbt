///|
/// Single-session passcode pairing and throttle state for the phone endpoint.
struct Pairing {
  pin : String
  mut failures : Int32
  mut blocked_until : Int64
  mut session : String
  mut expires : Int64
}

///|
/// Create a new pairing state with a freshly generated 6-digit passcode.
pub fn Pairing::new() -> Pairing raise {
  { pin: passcode(), failures: 0, blocked_until: 0L, session: "", expires: 0L, }
}

///|
/// Return the active 6-digit passcode.
pub fn Pairing::pin(self : Pairing) -> String {
  self.pin
}

///|
/// Verify `pin` at timestamp `now` (Unix ms) and issue a replacement session token.
///
/// Five consecutive failures pause authentication for 60 seconds (`429`).
/// A valid login invalidates any prior phone session and lasts 10 minutes.
pub fn Pairing::login(
  self : Pairing,
  pin : String,
  now : Int64,
) -> String raise {
  if now < self.blocked_until {
    raise Reject(429, "验证已暂停，请稍后重试")
  }
  if self.pin != pin {
    self.failures += 1
    if self.failures >= 5 {
      self.failures = 0
      self.blocked_until = now + 60000L
      raise Reject(429, "口令连续错误 5 次，暂停验证 1 分钟")
    }
    raise Reject(401, "口令不正确，请查看电脑上的 6 位口令")
  }
  self.failures = 0
  self.session = token(24)
  self.expires = now + 600000L
  self.session
}

///|
/// Verify that `session` matches the active session and has not expired at `now`.
pub fn Pairing::authorize(
  self : Pairing,
  session : String,
  now : Int64,
) -> Unit raise Problem {
  guard session != "" && session == self.session && now < self.expires else {
    raise Reject(401, "请重新输入电脑上的口令，内容已保留")
  }
}

///|
/// Check whether `host` is a loopback (`127.0.0.1`) or RFC 1918 private IPv4 address.
pub fn allow_bind(host : String) -> Bool {
  if host == "127.0.0.1" {
    return true
  }
  let parts = host.split(".").to_array()
  guard parts.length() == 4 else { return false }
  let nums = []
  for part in parts {
    let n = @string.parse_int(part) catch { _ => return false }
    guard n >= 0 && n <= 255 && n.to_string() == part.to_owned() else {
      return false
    }
    nums.push(n)
  }
  nums[0] == 10 ||
  (nums[0] == 192 && nums[1] == 168) ||
  (nums[0] == 172 && nums[1] >= 16 && nums[1] <= 31)
}
