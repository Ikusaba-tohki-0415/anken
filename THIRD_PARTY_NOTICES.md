# 他の作品からの取り込み

このプラグインは、次の作品のスキルを取り込みます。どちらも MIT ライセンスです。ライセンスの全文を、下に写します。

写したスキルは、原典のファイルをそのまま `skills/` に置き、frontmatter の1行だけを `user-invocable: false` にしています。原典と同じかどうかは `tests/skills.sh` で確かめます。

ただし `domain-modeling` の `SKILL.md`、`ADR-FORMAT.md`、`GLOSSARY-FORMAT.md` は、案件フォルダに合わせて変えています。`GLOSSARY.md` を `用語集.md` に、`docs/adr/` を `決定記録/` に置き換え、ADR を依頼者に聞かずに書くように、`SKILL.md` の `### Offer ADRs sparingly` の見出しとその下の1文、`ADR-FORMAT.md` の `## When to offer an ADR` の見出しを変えました。

## pstack

- 原典: https://github.com/cursor/plugins/tree/main/pstack （確かめた版: 0.15.51、写したコミット: `e8c120c934bfba4e95da2644a9fa573181c92bff`）
- 取り込むスキル: `bro`、`in-your-own-words`、`ketchup`、`reframe`（`/うまくいえない` として使う）
- ライセンス: MIT、Copyright (c) 2026 Lauren Tan

```
MIT License

Copyright (c) 2026 Lauren Tan

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## mattpocock/skills

- 原典: https://github.com/mattpocock/skills （写したコミット: `adadb05629fd2a12717e1db6b4aa698116b6c3c9`。ライセンスは `1fffdf0c54d934d4cde43044cdf7477ec5284dfd` でも確かめた）
- 取り込むスキル: `skills/productivity/grilling`、`skills/engineering/domain-modeling`
- ライセンス: MIT、Copyright (c) 2026 Matt Pocock（原典の `LICENSE` で確認）

```
MIT License

Copyright (c) 2026 Matt Pocock

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
