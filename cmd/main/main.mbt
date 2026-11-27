///|
fn usage() -> String {
  let text =
    #|Usage:
    #|  moon run cmd/main --target js -- check INPUT.png [--max-bytes N] [--size WxH] [--no-metadata]
    #|  moon run cmd/main --target js -- strip INPUT.png -o OUTPUT.png
    #|  moon run cmd/main --target js -- verify ORIGINAL.png CLEANED.png
    #|  moon run cmd/main --target js -- --help
    #|
    #|check   Validate PNG structure, print a chunk report, and apply any submission rules.
    #|        --max-bytes limits file size; --size requires an exact width and height.
    #|        --no-metadata rejects tEXt, zTXt, iTXt, and eXIf chunks.
    #|strip   Remove those four chunk types and write to a new file.
    #|verify  Compare a candidate byte for byte with the original after stripping.
  text
}

///|
extern "js" fn arguments() -> FixedArray[String] =
  #|() => process.argv.slice(2)

///|
extern "js" fn fail(message : String, status : Int32) -> Unit =
  #|(message, status) => {
  #|  console.error(message);
  #|  process.exitCode = status;
  #|}

///|
extern "js" fn read_input(
  path : String,
  on_success : (Bytes) -> Unit,
  on_error : (String) -> Unit,
) -> Unit =
  #|(path, onSuccess, onError) => {
  #|  let bytes;
  #|  try {
  #|    bytes = require("node:fs").readFileSync(path);
  #|  } catch (error) {
  #|    onError("Cannot read input (" + error.code + ").");
  #|    return;
  #|  }
  #|  onSuccess(bytes);
  #|}

///|
extern "js" fn write_output(
  input_path : String,
  output_path : String,
  bytes : Bytes,
) -> String =
  #|(inputPath, outputPath, bytes) => {
  #|  const fs = require("node:fs");
  #|  const path = require("node:path");
  #|  if (path.resolve(inputPath) === path.resolve(outputPath)) {
  #|    return "Input and output must be different files.";
  #|  }
  #|  let fd;
  #|  try {
  #|    fd = fs.openSync(outputPath, "wx");
  #|  } catch (error) {
  #|    return error.code === "EEXIST"
  #|      ? "Output already exists."
  #|      : "Cannot create output (" + error.code + ").";
  #|  }
  #|  let failure = "";
  #|  try {
  #|    fs.writeFileSync(fd, bytes);
  #|  } catch (error) {
  #|    failure = "Cannot write output (" + error.code + ").";
  #|  }
  #|  try {
  #|    fs.closeSync(fd);
  #|  } catch (error) {
  #|    if (!failure) failure = "Cannot close output (" + error.code + ").";
  #|  }
  #|  if (failure) {
  #|    try {
  #|      fs.unlinkSync(outputPath);
  #|    } catch (error) {
  #|      failure += " Cannot remove incomplete output (" + error.code + ").";
  #|    }
  #|  }
  #|  return failure;
  #|}

///|
fn run_error(message : String) -> Unit {
  fail(message, 1)
}

///|
fn verify(original : String, candidate : String) -> Unit {
  read_input(
    original,
    fn(input) {
      match @png.strip_png(input) {
        Err(message) => run_error(message)
        Ok(expected) =>
          read_input(
            candidate,
            fn(actual) {
              if actual == expected {
                println(
                  "PASS: candidate matches the stripped original byte for byte.",
                )
              } else {
                run_error("FAIL: candidate differs from the stripped original.")
              }
            },
            run_error,
          )
      }
    },
    run_error,
  )
}

///|
fn main {
  match arguments() {
    ["-h"] | ["--help"] | ["help"] => println(usage())
    ["check", path, .. flags] =>
      match parse_rules(flags) {
        Ok(rules) =>
          read_input(path, fn(input) { check(input, rules) }, run_error)
        Err(message) => fail(message + "\n" + usage(), 2)
      }
    ["verify", original, candidate] => verify(original, candidate)
    ["strip", source, "-o", destination] =>
      read_input(
        source,
        fn(input) {
          match @png.strip_png(input) {
            Ok(bytes) => {
              let error = write_output(source, destination, bytes)
              if error != "" {
                run_error(error)
              }
            }
            Err(message) => run_error(message)
          }
        },
        run_error,
      )
    _ => fail(usage(), 2)
  }
}
