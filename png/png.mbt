///|
/// Dimensions and counts from a static PNG container. Text and Exif payloads
/// are never decoded or included in the report.
pub(all) struct PngDetails {
  width : Int32
  height : Int32
  bit_depth : Int32
  color_type : Int32
  chunk_count : Int32
  idat_count : Int32
  text_count : Int32
  exif_count : Int32
  metadata_count : Int32
}

///|
pub fn PngDetails::report(self : PngDetails) -> String {
  let report =
    $|Dimensions: \{self.width} x \{self.height}
    $|Bit depth: \{self.bit_depth}
    $|Color type: \{self.color_type}
    $|Chunks: \{self.chunk_count}
    $|IDAT chunks: \{self.idat_count}
    $|Text chunks: \{self.text_count}
    $|Exif chunks: \{self.exif_count}
    $|Removable metadata chunks: \{self.metadata_count}
    $|Scope: PNG container structure and chunk CRCs. Image data was not decoded.
  report
}

///|
priv struct Chunk {
  name : String
  data_start : Int32
  length : Int32
  next : Int32
}

///|
priv suberror PngError {
  PngError(String)
}

///|
fn read_u32(input : Bytes, i : Int32) -> UInt32 {
  (input[i].to_uint() << 24) |
  (input[i + 1].to_uint() << 16) |
  (input[i + 2].to_uint() << 8) |
  input[i + 3].to_uint()
}

///|
let crc_table : FixedArray[UInt32] = FixedArray::makei(256, fn(index) {
  let mut value = index.reinterpret_as_uint()
  for _ in 0..<8 {
    value = if (value & 1U) == 0U {
      value >> 1
    } else {
      (value >> 1) ^ 0xedb88320U
    }
  }
  value
})

///|
fn chunk_crc(input : Bytes, start : Int32, end : Int32) -> UInt32 {
  let mut value = 0xffffffffU
  for i in start..<end {
    let index = ((value ^ input[i].to_uint()) & 255U).reinterpret_as_int()
    value = (value >> 8) ^ crc_table[index]
  }
  value ^ 0xffffffffU
}

///|
fn uppercase(byte : Byte) -> Bool {
  byte >= b'A' && byte <= b'Z'
}

///|
fn read_chunk(input : Bytes, pos : Int32) -> Chunk raise PngError {
  let remaining = input.length() - pos
  guard remaining >= 12 else {
    raise PngError("Truncated chunk at byte \{pos}")
  }
  let raw_length = read_u32(input, pos)
  // Comparing before converting or adding keeps all subsequent indices in range.
  guard raw_length <= (remaining - 12).reinterpret_as_uint() else {
    raise PngError("Invalid chunk length at byte \{pos}")
  }
  let length = raw_length.reinterpret_as_int()
  let start = pos + 8
  let data_end = start + length
  for i in (pos + 4)..<start {
    let byte = input[i]
    guard uppercase(byte) || (byte >= b'a' && byte <= b'z') else {
      raise PngError("Invalid chunk name at byte \{pos}")
    }
  }
  guard uppercase(input[pos + 6]) else {
    raise PngError("Invalid reserved bit in chunk name at byte \{pos}")
  }
  let name = String::from_array([
    input[pos + 4].to_char(),
    input[pos + 5].to_char(),
    input[pos + 6].to_char(),
    input[pos + 7].to_char(),
  ])
  guard chunk_crc(input, pos + 4, data_end) == read_u32(input, data_end) else {
    raise PngError("CRC mismatch in \{name} at byte \{pos}")
  }
  { name, data_start: start, length, next: data_end + 4, }
}

///|
fn valid_depth(color : Int32, depth : Int32) -> Bool {
  match color {
    0 => depth == 1 || depth == 2 || depth == 4 || depth == 8 || depth == 16
    3 => depth == 1 || depth == 2 || depth == 4 || depth == 8
    2 | 4 | 6 => depth == 8 || depth == 16
    _ => false
  }
}

///|
fn walk(
  input : Bytes,
  on_drop : (Int32, Int32) -> Unit,
) -> PngDetails raise PngError {
  guard input.has_prefix(b"\x89PNG\r\n\x1a\n") else {
    raise PngError("Invalid PNG signature")
  }
  let header = read_chunk(input, 8)
  guard header.name == "IHDR" && header.length == 13 else {
    raise PngError("First chunk must be a 13-byte IHDR")
  }
  let base = header.data_start
  let width = read_u32(input, base)
  let height = read_u32(input, base + 4)
  guard width > 0U &&
    height > 0U &&
    width <= 0x7fffffffU &&
    height <= 0x7fffffffU else {
    raise PngError("Invalid image dimensions")
  }
  let depth = input[base + 8].to_int()
  let color = input[base + 9].to_int()
  guard valid_depth(color, depth) else {
    raise PngError("Invalid color type or bit depth")
  }
  guard input[base + 10] == 0 && input[base + 11] == 0 && input[base + 12] <= 1 else {
    raise PngError("Unsupported IHDR compression, filter or interlace method")
  }
  let mut count = 1
  let mut palette = false
  let mut idats = 0
  let mut after_data = false
  let mut texts = 0
  let mut exifs = 0
  let mut pos = header.next
  while pos < input.length() {
    let chunk = read_chunk(input, pos)
    count += 1
    if idats > 0 && chunk.name != "IDAT" {
      after_data = true
    }
    match chunk.name {
      "IHDR" => raise PngError("Duplicate IHDR")
      "acTL" | "fcTL" | "fdAT" => raise PngError("Animated PNG is unsupported")
      "PLTE" => {
        guard !palette && idats == 0 && color != 0 && color != 4 else {
          raise PngError("Unexpected PLTE")
        }
        guard chunk.length > 0 && chunk.length <= 768 && chunk.length % 3 == 0 else {
          raise PngError("Invalid palette length")
        }
        guard color != 3 || chunk.length / 3 <= 1 << depth else {
          raise PngError("Palette exceeds indexed bit depth")
        }
        palette = true
      }
      "IDAT" => {
        guard !after_data else {
          raise PngError("IDAT chunks must be consecutive")
        }
        guard color != 3 || palette else {
          raise PngError("Indexed images require PLTE before IDAT")
        }
        idats += 1
      }
      "IEND" => {
        guard chunk.length == 0 && chunk.next == input.length() else {
          raise PngError("IEND must be empty and last")
        }
        guard idats > 0 else { raise PngError("Missing IDAT") }
        return {
          width: width.reinterpret_as_int(),
          height: height.reinterpret_as_int(),
          bit_depth: depth,
          color_type: color,
          chunk_count: count,
          idat_count: idats,
          text_count: texts,
          exif_count: exifs,
          metadata_count: texts + exifs,
        }
      }
      "tEXt" | "zTXt" | "iTXt" => {
        texts += 1
        on_drop(pos, chunk.next)
      }
      "eXIf" => {
        exifs += 1
        on_drop(pos, chunk.next)
      }
      _ =>
        if uppercase(input[pos + 4]) {
          raise PngError("Unsupported critical chunk \{chunk.name}")
        }
    }
    pos = chunk.next
  }
  raise PngError("Missing IEND")
}

///|
fn scan(
  input : Bytes,
  on_drop : (Int32, Int32) -> Unit,
) -> Result[PngDetails, String] {
  Ok(walk(input, on_drop)) catch {
    PngError(message) => Err(message)
  }
}

///|
/// Inspect structure and CRCs without inflating IDAT or ancillary payloads.
pub fn details_png(input : Bytes) -> Result[PngDetails, String] {
  scan(input, fn(_, _) { () })
}

///|
/// Return an English report without exposing any text or Exif contents.
pub fn inspect_png(input : Bytes) -> Result[String, String] {
  details_png(input).map(fn(details) { details.report() })
}

///|
/// Omit tEXt, zTXt, iTXt and eXIf, copying retained bytes in their original order.
pub fn strip_png(input : Bytes) -> Result[Bytes, String] {
  let output = @buffer.Buffer()
  let mut last_kept = 0
  let result = scan(input, fn(start, end) {
    output.write_bytesview(input[last_kept:start])
    last_kept = end
  })
  match result {
    Err(message) => Err(message)
    Ok(_) =>
      if last_kept == 0 {
        Ok(input)
      } else {
        output.write_bytesview(input[last_kept:])
        Ok(output.to_bytes())
      }
  }
}
