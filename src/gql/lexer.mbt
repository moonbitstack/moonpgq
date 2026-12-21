// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0
// Minimal ISO/IEC 39075 GQL lexer supporting QPP and SHORTEST path modes.

///|
priv enum GqlToken {
  Word(String)
  Int(Int32)
  Symbol(String)
  Text(String)
  End
}

///|
fn tokenize_gql(src : String) -> Array[GqlToken] {
  let out : Array[GqlToken] = []
  let mut i = 0
  let n = src.length()
  while i < n {
    let ch = src[i]
    if ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' {
      i += 1
      continue
    }
    if ch == '\'' || ch == '"' {
      let q = ch
      i += 1
      let buf = StringBuilder()
      while i < n && src[i] != q {
        buf.write_char(src[i].to_int().unsafe_to_char())
        i += 1
      }
      if i < n {
        i += 1
      }
      out.push(GqlToken::Text(buf.to_string()))
      continue
    }
    if ch >= '0' && ch <= '9' {
      let mut val = 0
      while i < n && src[i] >= '0' && src[i] <= '9' {
        val = val * 10 + (src[i].to_int() - '0'.to_int())
        i += 1
      }
      out.push(GqlToken::Int(val))
      continue
    }
    if (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch == '_' {
      let start = i
      while i < n {
        let c = src[i]
        if (c >= 'a' && c <= 'z') ||
          (c >= 'A' && c <= 'Z') ||
          (c >= '0' && c <= '9') ||
          c == '_' {
          i += 1
        } else {
          break
        }
      }
      out.push(GqlToken::Word(src.exact_view(start~, end=i).to_owned()))
      continue
    }
    out.push(GqlToken::Symbol(src.exact_view(start=i, end=i + 1).to_owned()))
    i += 1
  }
  out.push(GqlToken::End)
  out
}
