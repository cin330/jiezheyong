///|
struct Pairing {
  pin : String
  mut failures : Int32
  mut blocked_until : Int64
  mut session : String
  mut expires : Int64
}

///|
fn pairing() -> Pairing raise {
  { pin: passcode(), failures: 0, blocked_until: 0L, session: "", expires: 0L, }
}

///|
fn Pairing::login(self : Pairing, pin : String, now : Int64) -> String raise {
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
fn Pairing::authorize(
  self : Pairing,
  session : String,
  now : Int64,
) -> Unit raise Problem {
  guard session != "" && session == self.session && now < self.expires else {
    raise Reject(401, "请重新输入电脑上的口令，内容已保留")
  }
}

///|
fn allow_bind(host : String) -> Bool {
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
