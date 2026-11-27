///|
priv struct Rules {
  max_bytes : UInt64?
  size : (Int, Int)?
  no_metadata : Bool
}

///|
fn decimal(value : StringView) -> UInt64? {
  guard !value.is_empty() && value.all(ch => ch >= '0' && ch <= '9') else {
    return None
  }
  try Some(@string.parse_uint64(value, radix=10)) catch {
    _ => None
  }
}

///|
fn dimensions(value : String) -> (Int, Int)? {
  guard value.split_once("x") is Some((w, h)) else { return None }
  guard decimal(w) is Some(width) && decimal(h) is Some(height) else {
    return None
  }
  guard width > 0 && width <= 2147483647 && height > 0 && height <= 2147483647 else {
    return None
  }
  Some((width.to_int(), height.to_int()))
}

///|
fn parse_rules(flags : ArrayView[String]) -> Result[Rules, String] {
  let mut max_bytes = None
  let mut size = None
  let mut no_metadata = false
  for rest = flags {
    match rest {
      [] => break Ok({ max_bytes, size, no_metadata })
      ["--max-bytes", value, .. tail] => {
        guard max_bytes is None else { return Err("Duplicate --max-bytes.") }
        guard decimal(value) is Some(limit) else {
          return Err("--max-bytes requires an unsigned decimal integer.")
        }
        max_bytes = Some(limit)
        continue tail
      }
      ["--size", value, .. tail] => {
        guard size is None else { return Err("Duplicate --size.") }
        guard dimensions(value) is Some(expected) else {
          return Err("--size requires positive PNG dimensions in WxH form, e.g. 64x32.")
        }
        size = Some(expected)
        continue tail
      }
      ["--no-metadata", .. tail] => {
        guard !no_metadata else { return Err("Duplicate --no-metadata.") }
        no_metadata = true
        continue tail
      }
      _ => break Err("Unknown or incomplete check option.")
    }
  }
}

///|
fn rule(passed : Bool, description : String) -> Bool {
  let status = if passed { "PASS" } else { "FAIL" }
  println("\{status}: \{description}")
  passed
}

///|
fn check(input : Bytes, rules : Rules) -> Unit {
  match @png.details_png(input) {
    Err(message) => run_error(message)
    Ok(details) => {
      println(details.report())
      let mut passed = true
      if rules.max_bytes is Some(limit) {
        let actual = input.length()
        passed = rule(actual.to_uint64() <= limit, "\{actual} bytes (maximum \{limit})") && passed
      }
      if rules.size is Some((w, h)) {
        passed = rule(
          details.width == w && details.height == h,
          "\{details.width}x\{details.height} pixels (required \{w}x\{h})",
        ) && passed
      }
      if rules.no_metadata {
        passed = rule(
          details.metadata_count == 0,
          "\{details.metadata_count} text/EXIF chunks (required 0)",
        ) && passed
      }
      if !passed {
        run_error("Submission checks failed.")
      }
    }
  }
}
