# Changelog

## 1.6.1
- gnuplot 環境 (内蔵の作図) に、棒グラフ (with boxes・set boxwidth・set style fill solid)、histogram (set style data histograms・rowstacked・using 2:xtic(1) の目盛りの名前)、impulses、steps / fsteps / histeps、filledcurves、dots を追加。
- using の列の計算 (using 1:($2+$3))、plot 'data.dat' でのファイルの直接読み込み、set arrow、式の三項演算子と比較 (x>0 ? x : 0)、色名 (steelblue など) に対応。

## 1.6.0 (2026-12)
- fitalign environment: puts the fitted equation, coefficients (with standard uncertainties) and R^2 in the figure (topleft/bottomright/...) and in the text (align*); \equiv names a fit (F_1 \equiv f(x)); same in the python environment (F_1 \equiv fit(f)). Fixed a hang on f = lambda t, a: ... in the python environment.
- Curve fitting built in (no external Gnuplot/Python): \tlplotdata[fit=poly2|exp|expdecay|pow|log|gauss|lorentz|sin|dampsin|{expr; init}, eq=1..3], gnuplot-style fit f(x) $d using 1:2 via a,b with set fitlabel / sprintf / fit_eq, and Python curve_fit / polyfit / fitplot. Levenberg-Marquardt with parameter uncertainties from the covariance; the fitted equation is drawn on the figure as TeX. Checked against Gnuplot on the damped-oscillation data.

## 1.5.0 (2026-12)
- MaTeX bridge: matex_run.js runs a MaTeX (.mtexs) file from the command line (no VS Code window needed) and writes the figures made with Export[...] (PDF, PNG, ...) next to it, so TeX reports can \includegraphics them. The VS Code extension adds the command ProTeX: MaTeX (.mtexs) の図を作る.
- The external Gnuplot fallback is removed: every figure is drawn by the built-in plotter (no _protex_gp folder, no -shell-escape for figures). Unsupported gnuplot syntax now gives a warning.
- Excel (.xlsx) reading works while the file is open in Excel: it reads the file into memory and unzips it itself; a copy in _protex_xl/ is only the last resort.

## 1.4.0 (2026-12)
- Added linfitw(xs, ys, sy, sx): weighted least squares with uncertainties in both x and y (effective-variance method). The slope and intercept come back as correlated uncertain values, with chi-square, degrees of freedom and the error scale factor.

## 1.3.0 (2026-12)
- Fortran and C expressions also follow TeX notation: use ^ for powers in Fortran (no **), and \frac / \dfrac for division (no / operator).
- ProTeX now writes <jobname>-half.tex: a separate document that typesets only the half-comment statements (fractions, italics) so the math can be checked by eye.

## 1.2.0 (2026-12)
- TeX notation is now strict: division must be written with \frac or \dfrac. The / and \div operators are rejected in TeX-style expressions.
- User macros from \newcommand / \renewcommand / \providecommand / \def can be used inside expressions.
- Added \bigl \bigr \Bigl ..., \mod, ^\circ (degrees), \bar{x} \vec{v} \hat{x} ..., sgn().

## 1.1.0 (2026-12)
- Added protexc.sty: the c environment (a C subset interpreter).

## 1.0.0 (2026-12)
- First public release: protex, protexmath, protexpy, protexfortran.

## 1.5.0
- Excel ranges in expressions (`K1:K3`, `Sheet!K1:K3`) with `\protexdata{file.xlsx}`; `\mathrm{mean}(K1:K3)` gives mean ± uncertainty.
- `gnuplot` environment (cairolatex); `data=x y y.err` passes ProTeX lists as `\$data`.
- All plots (pgfplots and gnuplot): box on all four sides, major and minor ticks on all four sides.
- All plots from every language (tlplot, plot, listplot, plt.plot) are now drawn by Gnuplot (falls back to pgfplots if Gnuplot is unavailable; PROTEX_PLOT=pgfplots forces pgfplots).

## 1.6.0
- Definitions with `\equiv`; names are one letter plus a subscript, label subscripts upright (`T_{\ma{ad}}`), list elements as `T_{\ma{ad},i}`.
- `\pt{expr}` and `\ps{expr}` (signed value); `calcu` environment (`{k}{R} \approx[2]`).
- `data` environment: `\import`, `\sheet`, `\data{name \equiv K1:K3}`; `\data{K1:K3}` in expressions; 2D ranges become matrices.
- `mean` of equal values (or one value): uncertainty = least count / (2*sqrt(3)); least count from the written decimals.
- Half-comment PDF: `name \equiv expr = numbers substituted = value`, handwritten forms (`|x|`, bar, sigma, braces with index range), automatic line breaking.
- Tools: `rename_names.lua`, `ma_subscripts.lua`, `frac_convert.lua`.

## 1.6.1
- calcu is now a superset of align (`&`, `\\\\`, `\label`, `\notag` pass through); `{a}{b} =` / `\approx[n]` rows are computed from defined symbols, undefined symbols stay as letters.

## 1.6.2
- Faster: pgfplots (about 2 s to load) is now loaded only when needed (axis written directly, animate used, or Gnuplot not found); `PROTEX_PROFILE=1` prints ProTeX's own time.
- xcolor is always loaded.

## 1.7.1
- Excel cells stored as text (e.g. `1234.30`) are read as numbers and keep their written decimals (trailing zeros count), so the least-count rule works for Excel data.
- A one-cell range (`E2:E2`) returns a plain number, not a one-element list; the `data` environment displays it.
- Documented: never redefine `\notag` (e.g. `\renewcommand{\notag\\}{...}` swallows the following `\\`); a stale `protex.sty` in the document folder shadows the installed one.

## 1.7.0
- Built-in plotting: all figures (tlplot, plot, listplot, plt.plot) and the supported subset of the gnuplot environment are drawn by ProTeX itself with PDF operators (no external gnuplot, no figure files, no -shell-escape; negligible compile time). External gnuplot is used only for unsupported scripts. pgfplots is no longer loaded unless requested.

## 1.8.0
- Works with any TeX engine: `texlua protex_pre.lua doc.tex --engine=uplatex|platex|xelatex|pdflatex` runs ProTeX's rewriting ahead of time and writes a plain `doc-pre.tex` (`protexcompat.sty` replaces protex; ltjsarticle becomes bxjsarticle; figures use pgfplots). `protex_build.ps1` does preprocessing + typesetting. LuaLaTeX still runs ProTeX directly.
- protex_build.ps1: figure PDFs are rewritten with Ghostscript into _protex_fig (-dUseCropBox, PDF 1.4) before typesetting with dvipdfmx/xdvipdfmx, fixing unreadable PDFs and oversized figures; extractbb runs with relative paths; XeLaTeX gets a Japanese font automatically; build failures are reported correctly.

## 1.9.0
- Added `\lg` (common logarithm) to expressions.
- tools/convert_report.ps1: rewrites a hand-typed lab report into ProTeX form from a spec file (measured values become definitions in a half-comment block; a value that recomputes to exactly the printed one becomes a computed value, otherwise it stays an input so the typeset result does not change; values whose display differs from the printed form are left as typed). Example: tools/spec_example.ps1 (with examples/report_example.tex).

## 1.10.0
- Added a VS Code extension (vscode-extension/: build with time and diagnostics, PDF and half-comment PDF, package installer, stale-.sty check, snippets; the .vsix is built without npm).
- Added a documentation website (docs/, static HTML): install steps, guide, command-reference PDF, other-engine guide, troubleshooting, and a feedback form with photo attachment (save locally / export / GitHub issue / mail / optional endpoint).
- Added Git scaffolding (.gitignore, .gitattributes, issue templates, GitHub Pages workflow, CONTRIBUTING.md).

## 1.11.0
- Non-LuaTeX engines can now typeset ProTeX documents directly: protex.sty loads protexbridge.sty when not running under LuaTeX; with -shell-escape it runs `texlua protex_pre.lua --body` on the main file and inputs the rewritten body. protex_pre.lua got a `--body` flag (and accepts value-less flags). VS Code extension 1.1.0: `protex.nonLuaMode` (bridge/script).

## 1.11.1
- Added mathematica.sty to the repository (\usepackage{mathematica} is used by the examples and the site but the file was missing from the public tree); the VS Code extension bundles it. Added docs/downloads/overleaf-test.zip (demo + .sty) for trying ProTeX on Overleaf.

## 1.12.0
- Added the `Cplpl` environment (alias `cpp`): a C++ subset translated to the C subset (src/protex_cpp.lua, embedded in protex.sty as a string and loaded only on first use): iostream (cout/cin/endl/getline/fixed/setprecision/setw), bool/nullptr/auto, reference parameters and variables, new/delete, default arguments, class/struct with member functions, constructors and this, vector<int|double|char|long|string>, string, range-for. Division still uses \frac. Added `\lg` earlier; added tests/test_cpp.lua.

## 1.13.0
- Division can now be written `a/b`, `\div`, `\frac{a}{b}` or `\dfrac{a}{b}` everywhere (TeX-style expressions, Python, Fortran, C, C++); `/=` works in C. Integer `/` truncates in C and Fortran. Previously `/` and `\div` were rejected (1.2.0). The twelve lab reports were rebuilt and are unchanged.

## 1.14.0
- Built-in short macros, available without \newcommand (your own definition of the same name wins; the TeX side uses \providecommand at \AtBeginDocument, the expression side registers them as defaults): \ma \m \f \df \dis \te \teb \p \anA \limit \kakko \kakukakko \nami \daikakko \inte \hyoukabo. Also in protexcompat.sty (preprocessed output and the non-LuaTeX bridge).

## 1.15.0
- Feedback form: the Send button now supports a Google Apps Script receiver (`endpointType: "gas"`): the post is JSON with base64 photos, sent as text/plain in no-cors mode; a hidden honeypot field filters bots. tools/feedback_receiver.gs stores each post in a Google Sheet and a Drive folder (owner only) and emails the owner; tools/FEEDBACK_SETUP.md gives the steps. endpoint is still empty until you set it.

## 1.16.0
- Site: public Q&A page (qa.html: visitors ask without an account; answers typed into the Google Sheet appear on the page, loaded from the web app with GET ?action=qa) and private contact page (contact.html: reply e-mail + question/request/idea/bug; the owner's reply typed into the sheet is e-mailed by a 5-minute trigger). tools/feedback_receiver.gs now routes three kinds (feedback / question / private) into three sheet tabs, rate-limits each entrance, escapes formula-like text, and notifies the owner by e-mail (private posts set reply-to to the sender). Honeypot field on every form.

## 1.16.1
- Site: feedback pages (qa / feedback / contact) are closed for now: config.js feedbackOpen is false, so they disappear from the menu and show a 'preparing' notice with a link to GitHub Issues; other pages point to Issues. Set feedbackOpen: true together with endpoint to open them.

## 1.17.0
- Added the `java` and `javascript` (alias `js`) environments (src/protex_jsjava.lua, loaded only on first use). Expressions are TeX-style and TeX wins on conflicts: `^` is power (XOR is `\oplus`), `n!` is factorial (not is `\neg`), `|x|` is absolute value (`||` is rejected; or is `\lor`), and is `\land`, `\bmod` for remainder, `\ll \gg` shifts, `\neq \le \ge`, `\frac \sqrt \cdot \times`. JavaScript: let/const, arrow functions, classes, template strings, arrays/objects, try/catch. Java: classes, static main, arrays, ArrayList, String, Math, Scanner, printf. Added tests/test_jsjava.lua and examples/java_js_sample.tex.

## 1.17.1
- TeX stand-ins for symbols TeX takes over, in every language: \oplus (XOR), \land \lor (logical and/or), \wedge \vee (bitwise and/or), \neg (not), \bmod, \ll \gg, \le \ge \ne, and compound forms such as \oplus= \bmod= \ll=. Java/JavaScript: ^= is power-assign; C/C++: \oplus etc. mapped to the C symbols; Python/Fortran: \land \lor \neg become and/or/not (.and./.or./.not.).

## 1.17.2
- Python: bit operators in TeX form (\wedge \vee \oplus \ll \gg \bmod); ^ stays power. VS Code extension 1.4.0 (snippets ptjs, ptjava), command summary and site guide updated.

## 1.18.0
- Added the matlab (octave), julia and R environments (src/protex_sci.lua, loaded only on first use): vectors, matrices, ranges, functions, control flow, comprehensions (Julia), TeX-style expressions (^ power, \frac, \sqrt, \bmod, \land \lor \oplus \neg, A^{\top} for transpose). Added tests/test_sci.lua and examples/sci_sample.tex. VS Code extension 1.5.0.

## 1.19.0
- Added the pythonpl environment (Python plus complex numbers and quaternions: quat, qi qj qk, conj, abs, exp, log, sqrt, sin, cos, qaxis/qrotate, slerp; src/protex_hyper.lua, loaded only on first use). matlab/julia/R: complex numbers (3+4i / 3+4im), quaternions, and plots (plot, scatter, xlabel, ylabel, title, legend) drawn by the built-in plotter. Legend/axis labels containing ^ no longer break the native plotter. VS Code extension 1.6.0.

## 1.20.0
- Added the mathematicapl environment (src/protex_mathpl.lua, loaded only on first use): integrate, limit, sum/product with a variable, nsolve, eigenvalues, trace, matrixpower, nested-list matrices for det/inverse/transpose/dot, complex numbers and quaternions. Python bit operators and logic symbols are now enabled only in pythonpl (plain python is unchanged and lighter). VS Code extension 1.7.0.

## 1.20.1
- TeX-style calculus: \lim_{x \to a} f (mathematicapl, numeric), \frac{d}{dx} f, \frac{d^n}{dx^n} f, \frac{\partial}{\partial x} f and \partial_x f (symbolic, every mathematica-style environment). \int and \sum already worked in the plain environment.

## 1.21.0
- TeX-style calculus in the programming languages: \int \sum \prod \lim \frac{d}{dx} \partial_x work inside python, js, java, matlab, julia and R (src/protex_calc.lua, loaded only when a line uses them; numeric). JavaScript/Java/MATLAB/Julia/R accept implicit multiplication after a number (3x^2, 2\pi). Julia (x) -> ... lambdas. Not available in C, C++ and Fortran.

## 1.22.0
- Indefinite integrals in the programming languages: `F = \int x^2 \, dx` returns a function F (constant of integration 0).
- Added vscode-mthmtc/: two VS Code notebook extensions that run a Wolfram kernel (wolframscript). mthmtc (.mth) opens and runs ordinary Mathematica notebooks; MaTeX (.mtex) is a superset where input is typed as TeX math (\int, \frac{d}{dx}, \lim, \sum, \mathrm{plot3d}(...), matrices) and translated to the Wolfram language (Wolfram syntax can be mixed in). Plot/3D are images; Animate/Manipulate/ListAnimate are rendered as animated GIFs (3D is static; Manipulate sliders are not interactive).

## 1.22.1
- Fixed \mathrm{factor} failing for polynomials such as x^15-1 and x^20-1 (rational overflow in the Kronecker search). \mathrm{nintegrate} no longer fails when the integrand is 0/0 at an endpoint (sin(x)/x). The Mathematica notebook extensions set the kernel's working directory to the notebook folder (1.0.2).

## 1.22.2
- Mathematica extensions 1.1.0: the kernel starts when a notebook is opened and graphics export is warmed up (first Plot: ~31-40 s -> 0.4 s; the wait moves to the background). Setting prewarm / timingLog. Benchmarks in vscode-mthmtc/tests (bench_vs_mathematica.js, bench/).

## 1.22.3
- No more false warnings for formulas such as lambda = -gamma +- sqrt(...) written in running text: a line with \pm that cannot be registered as a measurement because of an undefined symbol is just a formula and is left silently as typed (the three reports that showed 2 warnings now show none; output unchanged).
