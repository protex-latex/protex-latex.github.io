**English** | [日本語](README.ja.md) | [Website / 解説サイト](https://protex-latex.github.io/)

# ProTeX

**Compute inside your TeX document and typeset the results automatically.**

ProTeX is a LuaLaTeX package (other engines through a preprocessor, see below). You write measurements and
formulas once, in ordinary math notation, inside a hidden block; the body of the document just refers to the
names, and the numbers (with uncertainties) appear by themselves. Change one measurement and every dependent
number updates. No external Python, Mathematica, Fortran, or Gnuplot is needed: the computation and the plots run inside Lua.

```latex
\documentclass{ltjsarticle}
\usepackage{amsmath,siunitx}
\usepackage{protexmath}
\begin{document}
\begin{halfcomment}            % nothing here appears in the PDF
\begin{pyprog}
\mathrm{L}  = \{1078.0, 1075.0, 1075.8\}
\mathrm{Lm} = \mathrm{mean}(\mathrm{L})            % value ± standard error
\mathrm{a}  = 13.723 \pm 0.029
\mathrm{lam} = \frac{\mathrm{a}\cdot 50\cdot 10^{-3}}{\mathrm{Lm}}\cdot 10^{6}
\end{pyprog}
\end{halfcomment}
L = \tl{\mathrm{Lm}}, \quad \lambda = \tl[sig=2]{\mathrm{lam}}\ \mathrm{nm}
\end{document}
```

Uncertainties are propagated automatically (correlations through shared symbols are tracked).

## Features
- Uncertain values (`a \pm da`), `mean` (a column of equal readings gets least count / (2*sqrt(3))), least squares `linfit` / `linfitw`, tables, sums/products, user functions.
- `\equiv` definitions, `\pt{}` / `\ps{}` (value, signed value), `calcu` (a superset of `align` that computes `{a}{b} =` rows).
- `data` environment: read Excel ranges (`\import{book.xlsx}`, `\data{T \equiv B2:B20}`), 1-D or 2-D.
- Built-in plots (`tlplot`, `gnuplot` environment subset): drawn by ProTeX with PDF operators, boxed on four sides with major/minor ticks; no external program.
- MaTeX bridge: `matex_run.js` runs a MaTeX (`.mtexs`) file from the command line and writes the figures made with `Export[...]` next to it; the VS Code extension has the command *ProTeX: MaTeX (.mtexs) の図を作る*.
- A second output, `<jobname>-half.tex`, typesets the half-comment statements (fractions, substituted numbers) for checking by eye.
- Small interpreters: `python`, `fortran`, `c` environments (subsets).

## Requirements
- TeX Live or MiKTeX with **LuaLaTeX** (direct use).
- Other engines (upLaTeX, pLaTeX, XeLaTeX, pdfLaTeX): use the preprocessor below. It needs `texlua` (always in TeX Live), `protexcompat.sty`, and for upLaTeX/XeLaTeX with PDF figures Ghostscript.

## Installation
Put the `*.sty` files next to your `.tex` file, or into `texmf/tex/latex/protex/` (MiKTeX: refresh the file-name database).
Do not leave an old `protex.sty` in a document folder: it hides the installed one.
Then run `lualatex yourfile.tex`.

## Other TeX engines
```powershell
.\protex_build.ps1 report.tex -Engine uplatex     # or xelatex / pdflatex / platex
```
`protex_pre.lua` (run by `texlua`) does ProTeX's rewriting ahead of time and writes a plain `report-pre.tex`
(protex -> `protexcompat`, ltjsarticle -> bxjsarticle, figures via pgfplots, Japanese font for XeLaTeX).
`protex_build.ps1` also rewrites figure PDFs with Ghostscript into `_protex_fig/` (dvipdfmx cannot read some PDFs).
Tested on seven lab reports with upLaTeX and XeLaTeX: no errors, same numbers as LuaLaTeX. Compile time is longer than direct LuaLaTeX.

## Files
| File | Purpose |
|---|---|
| `protex.sty` | core engine (generated from `src/`) |
| `protexmath.sty` | `\usepackage{protexmath}`: `halfcomment`, `pyprog`, `mathematica` environments |
| `protexpy.sty`, `protexfortran.sty`, `protexc.sty` | `python`, `fortran`, `c` environments |
| `protexcompat.sty` | minimal package used by preprocessed documents |
| `protex_pre.lua`, `protex_build.ps1` | preprocessor and build script for other engines |
| `to_xlsx.ps1` | moves numeric definitions of a half-comment block into an .xlsx and rewrites them as `\data` (Windows + Excel) |
| `rename_names.lua`, `ma_subscripts.lua`, `frac_convert.lua` | conversion helpers for existing documents |
| `src/` | Lua sources and `build_sty.ps1` |
| `examples/` | small working examples |
| `doc/commands-ja.pdf` / `.tex` | command reference (Japanese) |
| `CHANGELOG.md` | version history |

## Notes
- Never redefine `\notag` (e.g. `\renewcommand{\notag\\}{...}` swallows the following `\\`).
- The documentation and most warning messages are currently in **Japanese**. English documentation is planned.
- The environment names `mathematica`, `python`, `fortran` only describe the *syntax style*. ProTeX is **not affiliated with, endorsed by, or a replacement for** Wolfram Mathematica, Python, or any Fortran compiler.
- `pyext` / `pyanim` (real external Python) are optional legacy features and are not included.

## TeX notation rules
Division can be written `a/b`, `\div`, `\frac{a}{b}` or `\dfrac{a}{b}` (all the same; integer division truncates in C and Fortran). Macros you define with `\newcommand` / `\def` in the preamble work inside expressions. `30^\circ` means 30 degrees.

## The C environment
`\begin{c}[input={...}] ... \end{c}` runs a C program with an interpreter written in Lua (no compiler needed) and typesets the source and its output.
Supported: int/char/short/long/float/double/_Bool, arrays, pointers, struct/typedef/enum, recursion, function pointers, if/for/while/do/switch, `#define` (also function-like), the common `stdio`/`stdlib`/`string`/`math`/`ctype` functions, `malloc`/`free`, `scanf` (reads the `input` option).
Not supported: `union`, `goto`, file I/O, bit-fields, user-defined variadic functions, C++.

## Support
ProTeX is free. If it saves you time, you can support development via GitHub Sponsors / Ko-fi (see the Sponsor button on the repository).
Bug reports and example documents are also very welcome as issues.

## License
MIT. See `LICENSE`.

## Questions, answers and private contact (1.16)
- The site has a public Q&A page (visitors ask without an account; the owner types an answer into a Google Sheet column and it appears on the page) and a private contact page (reply e-mail address + question/request/idea; the owner writes a reply into a column and it is e-mailed automatically). Both, and the photo feedback form, post to one Google Apps Script web app owned by you (tools/feedback_receiver.gs, steps in tools/FEEDBACK_SETUP.md).

## Receiving feedback privately (1.15)
- The site's feedback form can post to a Google Apps Script web app you own (tools/feedback_receiver.gs, steps in tools/FEEDBACK_SETUP.md): text goes to a Google Sheet and photos to a Drive folder that only your account can open, with an email notice. Set `endpoint` and `endpointType: "gas"` in docs/assets/config.js.

## Website and VS Code extension
- `docs/` is a static website (open `docs/index.html`; GitHub Pages ready): install steps, guide, the command-reference PDF, and a feedback form that accepts photos.
- `vscode-extension/` is the VS Code extension (build, diagnostics, snippets); build the .vsix with `package.ps1`.

## Any TeX engine, directly (1.11)
- `uplatex -shell-escape doc.tex` (also xelatex / pdflatex): with `\usepackage{protex}` in the preamble, `protexbridge.sty` rewrites the body with `texlua protex_pre.lua` and reads it back. Needs `-shell-escape`, `protexbridge.sty`, `protexcompat.sty`, `protex_pre.lua` (and a class the engine supports). Tested: upLaTeX, XeLaTeX, pdfLaTeX (small examples). Untested: pLaTeX, Overleaf.

## C++ (Cplpl environment, 1.12)
- `\begin{Cplpl} ... \end{Cplpl}` runs a C++ subset (iostream, references, class/struct with member functions and constructors, vector, string, new/delete, range-for, auto). It is translated to the C subset and run by the same interpreter; the translator is loaded only when this environment is used. Not supported: templates, inheritance, operator overloading, destructors, STL containers other than vector/string.

## Built-in short macros (1.14)
- `\ma` (\mathrm), `\m` (thin space + \mathrm, for units), `\f` / `\df` (\frac / \dfrac), `\dis`, `\te` / `\teb` (\text / \textbf), `\p` (\partial), `\anA`, `\kakko` / `\kakukakko` / `\nami` (auto-sized brackets), `\limit`, `\inte`, `\daikakko`, `\hyoukabo` are available without `\newcommand`. Your own definition of the same name wins.
