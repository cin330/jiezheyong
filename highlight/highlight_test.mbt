///|
test "language auto-detection across all supported languages" {
  let c_src =
    #|#include <stdio.h>
    #|int main(void) {
    #|    int a, b;
    #|    scanf("%d %d", &a, &b);
    #|    printf("%d\n", a + b);
    #|    return 0;
    #|}
  assert_eq(@highlight.detect_language(c_src), C)

  let cpp_src =
    #|#include <iostream>
    #|#include <vector>
    #|using namespace std;
    #|int main() {
    #|    vector<int> v = {1, 2, 3};
    #|    cout << v.size() << endl;
    #|}
  assert_eq(@highlight.detect_language(cpp_src), Cpp)

  let mbt_src =
    #|///|
    #|pub fn greet(name : String) -> Unit {
    #|  guard !name.is_empty() else { return }
    #|  println("Hello \{name}")
    #|}
  assert_eq(@highlight.detect_language(mbt_src), MoonBit)

  let py_src =
    #|def fib(n):
    #|    if n <= 1:
    #|        return n
    #|    elif n == 2:
    #|        return 1
    #|    print(n)
    #|    return fib(n - 1) + fib(n - 2)
  assert_eq(@highlight.detect_language(py_src), Python)

  let rs_src =
    #|use std::collections::HashMap;
    #|fn main() {
    #|    let mut map: HashMap<&str, i32> = HashMap::new();
    #|    println!("{:?}", map);
    #|}
  assert_eq(@highlight.detect_language(rs_src), Rust)

  let java_src =
    #|import java.util.*;
    #|public class Main {
    #|    public static void main(String[] args) {
    #|        System.out.println("ok");
    #|    }
    #|}
  assert_eq(@highlight.detect_language(java_src), Java)

  let js_src =
    #|export async function fetchItems(url) {
    #|  const res = await fetch(url)
    #|  console.log(res.status === 200)
    #|  return res.json()
    #|}
  assert_eq(@highlight.detect_language(js_src), JavaScript)

  let sh_src =
    #|#!/usr/bin/env bash
    #|export FOO=1
    #|if [[ -f "$1" ]]; then
    #|  echo "found"
    #|fi
  assert_eq(@highlight.detect_language(sh_src), Shell)

  let json_src = "{\"version\": 1, \"items\": [{\"id\": \"abc\", \"done\": false}]}"
  assert_eq(@highlight.detect_language(json_src), Json)

  assert_eq(@highlight.detect_language("买牛奶和面包"), Plain)
}

///|
test "lossless round-trip across tricky multiline constructs and UTF-8 comments" {
  let samples : Array[(String, @highlight.Language)] = [
    (
      "#include <stdio.h>\n/* 多行\n   注释 */\nint main(void) {\n\t// 中文注释\n\tprintf(\"hi \\\"world\\\" %x\\n\", 0x2A);\n\treturn 0;\n}",
      C,
    ),
    (
      "def greet(name):\n    \"\"\"multiline\n    docstring\"\"\"\n    @decorator\n    return f'hello {name}' # 注释\n",
      Python,
    ),
    (
      "///|\n#derive(Eq)\npub fn raw() -> String {\n  let s =\n    #|line 1\n    #|line 2\n  s\n}",
      MoonBit,
    ),
    (
      "const msg = `line1\nline2 \\`escaped\\``;\nconsole.log(msg, 3.14e-2);",
      JavaScript,
    ),
    ("{\"key\": \"val\\\"ue\", \"num\": 42, \"ok\": true}", Json),
  ]
  for pair in samples {
    let (src, lang) = pair
    let res = @highlight.highlight(src, language=lang)
    assert_eq(res.reconstruct(), @highlight.normalize_newlines(src))
    assert_true(res.lines.length() >= 1)
  }
}

///|
test "HTML rendering escapes XSS payloads and applies semantic token classes" {
  let evil = "#include <stdio.h>\nconst char *s = \"<script>alert('x&y')</script>\";"
  let res = @highlight.highlight(evil, language=C)
  let html = res.to_html_lines()
  assert_eq(html.length(), 2)
  assert_true(html[0].contains("class=\"preproc\""))
  assert_true(html[0].contains("&lt;stdio.h&gt;"))
  assert_true(html[1].contains("&lt;script&gt;"))
  assert_false(html[1].contains("<script>"))
  assert_true(html[1].contains("&amp;"))
}

///|
test "code metrics detect indent styles, CRLF, and ANSI output" {
  let spaced = "def f():\r\n    x = 1\r\n    return x\r\n"
  let r1 = @highlight.highlight(spaced, language=Python)
  assert_true(r1.metrics.has_crlf)
  assert_eq(r1.metrics.indent_style, Spaces(4))
  assert_eq(r1.metrics.non_empty_lines, 3)

  let tabbed = "int main() {\n\treturn 0;\n}"
  let r2 = @highlight.highlight(tabbed, language=C)
  assert_false(r2.metrics.has_crlf)
  assert_eq(r2.metrics.indent_style, Tabs)
  let ansi = r2.to_ansi(max_lines=2)
  assert_true(ansi.contains("1 │ "))
  assert_true(ansi.contains("2 │ "))
  assert_false(ansi.contains("3 │ "))

  let mixed = "a\n\tb\n  c"
  let r3 = @highlight.highlight(mixed, language=Plain)
  assert_eq(r3.metrics.indent_style, Mixed)

  assert_eq(@highlight.Language::parse("mbt"), MoonBit)
  assert_eq(@highlight.Language::parse("C++").file_ext(), "cpp")
  assert_eq(@highlight.Language::parse("rs").label(), "Rust")
}
