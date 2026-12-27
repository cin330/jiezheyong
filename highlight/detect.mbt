///|
fn count_hits(haystack : String, needles : Array[(String, Int32)]) -> Int32 {
  let mut score = 0
  for pair in needles {
    let (needle, weight) = pair
    if haystack.contains(needle) {
      score += weight
    }
  }
  score
}

///|
fn looks_like_json(trimmed : String) -> Bool {
  if trimmed.length() < 2 {
    return false
  }
  let starts_obj = trimmed.has_prefix("{") && trimmed.has_suffix("}")
  let starts_arr = trimmed.has_prefix("[") && trimmed.has_suffix("]")
  if !starts_obj && !starts_arr {
    return false
  }
  if starts_obj {
    // Reject C/JS/MoonBit blocks that contain semicolons or `fn ` / `return ` without JSON keys.
    if trimmed.contains(";\n") || trimmed.contains("fn ") {
      return false
    }
    trimmed == "{}" || trimmed.contains("\":") || trimmed.contains("\" :")
  } else {
    trimmed == "[]" ||
    trimmed.contains("\"") ||
    trimmed.contains("{") ||
    trimmed.contains(",")
  }
}

///|
/// Automatically identify the most likely programming or data language of `code`.
pub fn detect_language(code : String) -> Language {
  let trimmed = code.trim().to_owned()
  if trimmed.is_empty() {
    return Plain
  }
  if looks_like_json(trimmed) {
    return Json
  }
  if trimmed.has_prefix("#!/bin/sh") ||
    trimmed.has_prefix("#!/bin/bash") ||
    trimmed.has_prefix("#!/usr/bin/env bash") ||
    trimmed.has_prefix("#!/usr/bin/env sh") {
    return Shell
  }
  if trimmed.has_prefix("#!/usr/bin/env python") {
    return Python
  }

  let moonbit_score = count_hits(code, [
    ("///|", 8),
    ("pub fn ", 5),
    ("pub struct ", 5),
    ("pub enum ", 5),
    ("pub(all) enum ", 7),
    ("suberror ", 8),
    ("#derive(", 7),
    ("errdefer ", 8),
    ("guard ", 4),
    (" -> Unit", 5),
    (" -> Int32", 6),
    (" -> String", 4),
    ("Array[", 4),
    ("#|", 4),
    ("fn main {", 4),
  ])
  let cpp_score = count_hits(code, [
    ("#include <iostream>", 8),
    ("#include <vector>", 7),
    ("#include <bits/stdc++.h>", 9),
    ("using namespace std", 8),
    ("std::", 6),
    ("cout <<", 6),
    ("cin >>", 6),
    ("template<", 6),
    ("template <", 6),
    ("nullptr", 5),
    ("class ", 2),
  ])
  let c_score = count_hits(code, [
    ("#include <stdio.h>", 8),
    ("#include <stdlib.h>", 7),
    ("#include <string.h>", 6),
    ("#include <math.h>", 6),
    ("#include \"", 4),
    ("printf(", 5),
    ("scanf(", 6),
    ("int main(", 6),
    ("malloc(", 5),
    ("sizeof(", 3),
    ("return 0;", 3),
  ])
  let py_score = count_hits(code, [
    ("def ", 5),
    ("elif ", 6),
    ("if __name__ ==", 8),
    ("print(", 4),
    ("import ", 3),
    ("from ", 2),
    ("self.", 4),
    (":\n    ", 4),
    ("None", 3),
    ("True", 2),
    ("False", 2),
  ])
  let rust_score = count_hits(code, [
    ("fn main()", 6),
    ("println!(", 7),
    ("let mut ", 5),
    ("use std::", 7),
    ("impl ", 4),
    ("#[derive(", 7),
    ("&mut ", 6),
    ("Result<", 4),
    ("Option<", 4),
    ("match ", 3),
  ])
  let java_score = count_hits(code, [
    ("public class ", 7),
    ("public static void main", 9),
    ("System.out.println", 8),
    ("import java.", 7),
    ("private final ", 5),
    ("implements ", 4),
    ("extends ", 3),
  ])
  let js_score = count_hits(code, [
    ("console.log(", 6),
    ("document.querySelector", 7),
    ("async function ", 6),
    ("function ", 4),
    ("const ", 3),
    (" => ", 4),
    ("export default", 6),
    ("export function", 5),
    ("import {", 4),
    ("===", 4),
  ])
  let sh_score = count_hits(code, [
    ("echo ", 3),
    ("export ", 3),
    ("if [ ", 5),
    ("if [[ ", 6),
    ("; then", 6),
    ("\nfi", 5),
    ("esac", 5),
    ("curl ", 3),
    ("chmod ", 4),
  ])

  let candidates : Array[(Language, Int32)] = [
    (MoonBit, moonbit_score),
    (Cpp, cpp_score),
    (C, c_score),
    (Python, py_score),
    (Rust, rust_score),
    (Java, java_score),
    (JavaScript, js_score),
    (Shell, sh_score),
  ]
  let mut best_lang = Language::Plain
  let mut best_score = 0
  for pair in candidates {
    let (lang, score) = pair
    if score > best_score {
      best_score = score
      best_lang = lang
    }
  }
  if best_score < 3 {
    Plain
  } else {
    best_lang
  }
}

///|
/// Split `code` into logical lines on `\n`, stripping any trailing `\r` per line.
fn split_lines(code : String) -> (Array[String], Bool) {
  let has_crlf = code.contains("\r\n")
  let lines : Array[String] = []
  for part in code.split("\n") {
    let s = part.to_owned()
    if s.has_suffix("\r") {
      lines.push(s[:s.length() - 1].to_owned())
    } else {
      lines.push(s)
    }
  }
  (lines, has_crlf)
}

///|
/// Compute structural code metrics (line counts, max line length, indent style).
pub fn analyze_metrics(code : String, language : Language) -> CodeMetrics {
  let (lines, has_crlf) = split_lines(code)
  let mut non_empty = 0
  let mut max_len = 0
  let mut tab_lines = 0
  let mut space_lines = 0
  let mut min_spaces = 9999
  for line in lines {
    if line.length() > max_len {
      max_len = line.length()
    }
    if !line.trim().is_empty() {
      non_empty += 1
      let mut leading_tabs = 0
      let mut leading_spaces = 0
      for c in line {
        if c == '\t' {
          leading_tabs += 1
        } else if c == ' ' {
          leading_spaces += 1
        } else {
          break
        }
      }
      if leading_tabs > 0 && leading_spaces > 0 {
        tab_lines += 1
        space_lines += 1
      } else if leading_tabs > 0 {
        tab_lines += 1
      } else if leading_spaces > 0 {
        space_lines += 1
        if leading_spaces < min_spaces {
          min_spaces = leading_spaces
        }
      }
    }
  }
  let indent_style = if tab_lines > 0 && space_lines > 0 {
    Mixed
  } else if tab_lines > 0 {
    Tabs
  } else if space_lines > 0 {
    Spaces(min_spaces)
  } else {
    None
  }
  {
    language,
    line_count: lines.length(),
    non_empty_lines: non_empty,
    max_line_length: max_len,
    indent_style,
    has_crlf,
  }
}
