// Complete chunk fixtures use precomputed IEEE CRC-32 values independent of the parser.

///|
fn signature() -> Bytes {
  b"\x89PNG\r\n\x1a\n"
}

///|
fn header() -> Bytes {
  b"\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x02\x00\x00\x00\x90wS\xde"
}

///|
fn pixels() -> Bytes {
  b"\x00\x00\x00\x0cIDATx\x9cc```\x00\x00\x00\x04\x00\x01\xf6\x178U"
}

///|
fn ending() -> Bytes {
  b"\x00\x00\x00\x00IEND\xaeB`\x82"
}

///|
fn check_rejected(data : Bytes) -> Unit raise {
  match inspect_png(data) {
    Err(_) => ()
    Ok(_) => fail("inspection accepted an invalid or unsupported container")
  }
  match strip_png(data) {
    Err(_) => ()
    Ok(_) => fail("strip accepted an invalid or unsupported container")
  }
}

///|
test "reads multibyte dimensions and rejects every truncated prefix" {
  let hdr = b"\x00\x00\x00\x0dIHDR\x00\x00\x01\x01\x00\x00\x00\x02\x01\x00\x00\x00\x00ptTJ"
  let idat = b"\x00\x00\x00\x0cIDATx\x9cc\x60\xa0\x1c\x00\x00\x00D\x00\x01\xd7\xe3H\xfd"
  let data = signature() + hdr + idat + ending()
  match details_png(data) {
    Ok(d) => {
      assert_eq(d.width, 257)
      assert_eq(d.height, 2)
      assert_eq(d.bit_depth, 1)
      assert_eq(d.color_type, 0)
      assert_eq(d.metadata_count, 0)
      assert_eq(d.chunk_count, 3)
    }
    Err(message) => fail(message)
  }
  for end in 0..<data.length() {
    check_rejected(data[:end].to_owned())
  }
}

///|
test "reports dimensions and metadata totals without printing metadata values" {
  let text = b"\x00\x00\x00\x13tEXtAuthor\x00fixture-note\xadn\x8fA"
  let exif = b"\x00\x00\x00\x0eeXIfII*\x00\x08\x00\x00\x00\x00\x00\x00\x00\x00\x00o\xca\x5cG"
  let data = signature() + header() + text + exif + pixels() + ending()
  match details_png(data) {
    Ok(details) => {
      assert_eq(details.width, 1)
      assert_eq(details.height, 1)
      assert_eq(details.metadata_count, 2)
      assert_eq(inspect_png(data), Ok(details.report()))
    }
    Err(message) => fail(message)
  }
  match inspect_png(data) {
    Ok(report) => {
      assert_true(report.contains("1 x 1"))
      assert_true(report.contains("Text chunks: 1"))
      assert_true(report.contains("Exif chunks: 1"))
      assert_false(report.contains("fixture-note"))
      assert_false(report.contains("Author"))
    }
    Err(message) => fail(message)
  }
}

///|
test "strip preserves IDAT, color, private chunks and exact ordering" {
  let before = b"\x00\x00\x00\x01sRGB\x00\xae\xce\x1c\xe9"
  let private_chunk = b"\x00\x00\x00\x03vpAg\x09\x01\x00\xcc^\x83#"
  let early_metadata = b"\x00\x00\x00\x13tEXtAuthor\x00fixture-note\xadn\x8fA" +
    b"\x00\x00\x00\x0bzTXtA\x00\x00x\x9c\x03\x00\x00\x00\x00\x01Mj\xac6"
  let late_metadata = b"\x00\x00\x00\x07iTXtA\x00\x00\x00\x00\x00A\xf2\xd6L\xac" +
    b"\x00\x00\x00\x0eeXIfII*\x00\x08\x00\x00\x00\x00\x00\x00\x00\x00\x00o\xca\x5cG"
  let kept = signature() +
    header() +
    before +
    pixels() +
    private_chunk +
    ending()
  let tagged = signature() +
    header() +
    before +
    early_metadata +
    pixels() +
    late_metadata +
    private_chunk +
    ending()
  assert_eq(strip_png(tagged), Ok(kept))
  assert_eq(strip_png(kept), Ok(kept))
}

///|
test "signature, lengths, CRC, chunk names and end boundary" {
  let start = signature() + header()
  let base = start + pixels() + ending()
  for
    data in [
      b"",
      b"GIF89a",
      base[:base.length() - 1].to_owned(),
      base + b"x",
      start + b"\xff\xff\xff\xffIDAT" + ending(),
      start + b"\x00\x00\x00\x40IDAT" + ending(),
      start + pixels() + b"\x00\x00\x00\x00IEND\xae\x42\x60\x83",
      start + b"\x00\x00\x00\x00aa0a\x0e8\x89P" + pixels() + ending(),
      start + b"\x00\x00\x00\x00aaaa\xad\x98\xe5E" + pixels() + ending(),
      start + pixels() + b"\x00\x00\x00\x01IEND\x09\xa8\xc6\xf7E",
      start + pixels(),
    ] {
    check_rejected(data)
  }
}

///|
test "IHDR order, parameter combinations and positive 31-bit dimensions" {
  for
    hdr in [
      b"\x00\x00\x00\x0dIHDR\x00\x00\x00\x00\x00\x00\x00\x01\x08\x02\x00\x00\x00\x7f\xb58\xe0",
      b"\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x80\x00\x00\x00\x08\x02\x00\x00\x00=~\x804",
      b"\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x04\x02\x00\x00\x00U\x87\xbe\xdf",
      b"\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x05\x00\x00\x00\x0d\xa0kg",
      b"\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x02\x01\x00\x00\x91\xb59\xe9",
      b"\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x02\x00\x01\x00\x89lb\x9f",
      b"\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x02\x00\x00\x02~y2\xf2",
      b"\x00\x00\x00\x01IHDR\x01Ex\x97\xab",
      pixels() + header(),
      header() + header(),
    ] {
    check_rejected(signature() + hdr + pixels() + ending())
  }
}

///|
test "IDAT is required and consecutive, APNG and unknown critical chunks are rejected" {
  let start = signature() + header()
  check_rejected(start + ending())
  for
    extra in [
      b"\x00\x00\x00\x08acTL\x00\x00\x00\x00\x00\x00\x00\x00\x89M\xc0\x10", b"\x00\x00\x00\x00fcTL\xd4%\x97Q",
      b"\x00\x00\x00\x00fdAT\xf5\xb3\xff\x96", b"\x00\x00\x00\x00TEST\xee\xea\x93\xb8",
    ] {
    check_rejected(start + extra + pixels() + ending())
  }
  check_rejected(
    start +
    pixels() +
    b"\x00\x00\x00\x03vpAg\x09\x01\x00\xcc^\x83#" +
    pixels() +
    ending(),
  )
  let image = start + pixels() + b"\x00\x00\x00\x00IDAT5\xaf\x06\x1e" + ending()
  assert_eq(strip_png(image), Ok(image))
}

///|
test "indexed palettes are required, bounded and precede IDAT" {
  let indexed = signature() +
    b"\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x01\x03\x00\x00\x00%\xdbV\xca"
  let palette = b"\x00\x00\x00\x06PLTE\x00\x00\x00\xff\xff\xff\xa5\xd9\x9f\xdd"
  let good = indexed + palette + pixels() + ending()
  assert_eq(strip_png(good), Ok(good))
  check_rejected(indexed + pixels() + ending())
  check_rejected(indexed + pixels() + palette + ending())
  check_rejected(indexed + palette + palette + pixels() + ending())
  check_rejected(
    indexed +
    b"\x00\x00\x00\x09PLTE\x00\x00\x00,,,\xff\xff\xff\x1df\xd8\x1c" +
    pixels() +
    ending(),
  )
  check_rejected(
    indexed + b"\x00\x00\x00\x01PLTEX\xac\xf8;\xb9" + pixels() + ending(),
  )
  check_rejected(
    signature() +
    b"\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x00\x00\x00\x00:~\x9bU" +
    palette +
    pixels() +
    ending(),
  )
}
