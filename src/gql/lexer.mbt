// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
#derive(Eq)
priv enum TokKind {
  Ident
  Number
  Str
  Sym
}

///|
priv struct GqlTok {
  kind : TokKind
  raw : String
  upper : String
}

///|
fn ascii_upper(s : String) -> String {
  let buf = StringBuilder()
  for i = 0; i < s.length(); i = i + 1 {
    let ch = s.get_char(i).unwrap_or(' ')
    if ch >= 'a' && ch <= 'z' {
      buf.write_char((ch.to_int() - 32).unsafe_to_char())
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn lex_gql(src : StringView) -> Array[GqlTok] {
  let text = src.to_owned()
  let out : Array[GqlTok] = []
  let mut i = 0
  let n = text.length()
  while i < n {
    let ch = text.get_char(i).unwrap_or(' ')
    if ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' {
      i += 1
      continue
    }
    if ch == '\'' || ch == '"' {
      let q = ch
      let start = i
      i += 1
      while i < n && text.get_char(i).unwrap_or('\u{0}') != q {
        if text.get_char(i).unwrap_or('\u{0}') == '\\' && i + 1 < n {
          i += 2
        } else {
          i += 1
        }
      }
      if i < n {
        i += 1
      }
      let raw = text.exact_view(start~, end=i).to_owned()
      out.push({ kind: TokKind::Str, raw, upper: raw, })
      continue
    }
    if ch >= '0' && ch <= '9' {
      let start = i
      while i < n {
        let c = text.get_char(i).unwrap_or(' ')
        if (c >= '0' && c <= '9') || c == '.' {
          i += 1
        } else {
          break
        }
      }
      let raw = text.exact_view(start~, end=i).to_owned()
      out.push({ kind: TokKind::Number, raw, upper: raw, })
      continue
    }
    if (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch == '_' {
      let start = i
      while i < n {
        let c = text.get_char(i).unwrap_or(' ')
        if (c >= 'a' && c <= 'z') ||
          (c >= 'A' && c <= 'Z') ||
          (c >= '0' && c <= '9') ||
          c == '_' {
          i += 1
        } else {
          break
        }
      }
      let raw = text.exact_view(start~, end=i).to_owned()
      out.push({ kind: TokKind::Ident, raw, upper: ascii_upper(raw), })
      continue
    }
    if i + 1 < n {
      let two = text.exact_view(start=i, end=i + 2).to_owned()
      if two == "<=" || two == ">=" || two == "<>" || two == "->" || two == "<-" {
        out.push({ kind: TokKind::Sym, raw: two, upper: two, })
        i += 2
        continue
      }
    }
    let raw = text.exact_view(start=i, end=i + 1).to_owned()
    out.push({ kind: TokKind::Sym, raw, upper: raw, })
    i += 1
  }
  out
}
