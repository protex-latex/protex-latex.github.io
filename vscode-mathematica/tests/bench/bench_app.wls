(* 本物の Mathematica (フロントエンド) で、ノートブックのセルを 1 つずつ実行して、時間を測る *)
file = $ScriptCommandLine[[2]];
out = $ScriptCommandLine[[3]];
t00 = AbsoluteTime[];
res = UsingFrontEnd[
  Module[{nb, cells, times = {}, t0},
    t0 = AbsoluteTime[];
    nb = NotebookOpen[file, Visible -> False];
    openT = AbsoluteTime[] - t0;
    cells = Cells[nb]; Print["cells: ", Length[cells], " ", Head[nb]];
    Do[
      SelectionMove[c, All, Cell];
      AppendTo[times, First@AbsoluteTiming[SelectionEvaluate[nb]]],
      {c, cells}];
    NotebookClose[nb];
    {openT, times}]];
total = AbsoluteTime[] - t00;
Export[out, <|"open" -> res[[1]], "cells" -> res[[2]], "total" -> total|>, "JSON"];