(* ProTeX / Mathematica 拡張のカーネル: 標準入力から  RUN:<base64 のコード>  (セルの実行) や  FRAME:<base64 の JSON>  (Manipulate・Animate の 1 コマ) の行を読み、
   結果を  <<PX:種類:base64>>  の行で返す。種類: text tex png x3d manip frame *)
$Pre = Identity;
pxB[s_String] := BaseEncode[StringToByteArray[s]];
pxEmit[kind_String, s_String] := WriteString["stdout", "<<PX:" <> kind <> ":" <> pxB[s] <> ">>\n"];
pxEmitJSON[kind_String, a_Association] := pxEmit[kind, ExportString[a, "RawJSON", "Compact" -> True]];
pxGfxHeads = {Graphics, Image, Image3D, Legended, GraphicsRow, GraphicsColumn, GraphicsGrid, Graph, Graph3D, Histogram, Histogram3D, GeoGraphics, Show};
pxIsGfx[e_] := MemberQ[pxGfxHeads, Head[e]];
(* 3D の図に、軸の名前・目盛り・フォントを付ける (画面側が、目盛りの数字と軸名を重ねて描く) *)
pxLabelText[Style[x_, ___]] := pxLabelText[x];
pxLabelText[x_String] := x;
pxLabelText[None] := "";
pxLabelText[x_] := ToString[x];
pxAxesTag[e_] := Quiet@Check[Module[{pr, lab, nm, tk, fam, def = {"x", "y", "z"}},
  pr = PlotRange /. AbsoluteOptions[e, PlotRange];
  lab = AxesLabel /. Options[e, AxesLabel];
  nm = If[MatchQ[lab, {_, _, _}], MapThread[If[#1 === None, #2, pxLabelText[#1]] &, {lab, def}], def];
  tk = (N[FindDivisions[#, 5]] & /@ pr);
  fam = FontFamily /. Flatten[{BaseStyle /. Options[e, BaseStyle]}];
  If[! StringQ[fam], fam = ""];
  "<PXAxes names='" <> StringRiffle[nm, "|"] <> "' x='" <> StringRiffle[ToString[#, InputForm] & /@ tk[[1]], " "] <> "' y='" <> StringRiffle[ToString[#, InputForm] & /@ tk[[2]], " "] <> "' z='" <> StringRiffle[ToString[#, InputForm] & /@ tk[[3]], " "] <> "' font='" <> fam <> "'/>"], ""];
pxX3D[e_] := Module[{s = ExportString[e, "X3D"], tag = pxAxesTag[e]},
  If[StringQ[tag] && tag =!= "", StringReplace[s, "<Scene>" -> "<Scene>" <> tag, 1], s]];(* 1 つの結果を、{kind, data} にする *)
pxResult[Null] := <|"kind" -> "none", "data" -> ""|>;
pxResult[e_] := Which[
  Head[e] === Graphics3D, <|"kind" -> "x3d", "data" -> pxX3D[e]|>,
  pxIsGfx[e], <|"kind" -> "png", "data" -> ExportString[e, {"Base64", "PNG"}]|>,
  True, <|"kind" -> "text", "data" -> ToString[e, InputForm], "tex" -> Quiet@Check[ToString[TeXForm[e]], ""]|>];
pxOut[e_] := Module[{r = pxResult[e]},
  Switch[r["kind"],
    "none", Null,
    "text", pxEmit["text", r["data"]]; If[StringQ[r["tex"]] && r["tex"] =!= "", pxEmit["tex", r["tex"]]],
    _, pxEmit[r["kind"], r["data"]]]];

(* ---- Manipulate / Animate / ListAnimate: 変数ごとのスライダーを、画面側につける。つまみを動かすたびに、FRAME で 1 コマ計算して返す *)
pxManips = <||>; pxManipId = 0;
SetAttributes[{pxSpec, pxName}, HoldAll];
pxName[s_] := SymbolName[Unevaluated[s]];
pxNum[x_] := If[NumericQ[x], N[x], x];
pxSpec[HoldComplete[{{v_Symbol, v0_, ___}, rest___}]] := pxSpec2[pxName[v], v0, DeleteCases[{rest}, _Rule | _RuleDelayed]];
pxSpec[HoldComplete[{v_Symbol, rest___}]] := pxSpec2[pxName[v], Automatic, DeleteCases[{rest}, _Rule | _RuleDelayed]];
pxSpec[_] := $Failed;
pxSpec2[n_, v0_, {a_?NumericQ, b_?NumericQ, d_?NumericQ}] := <|"name" -> n, "min" -> N[a], "max" -> N[b], "step" -> N[d], "init" -> N[If[v0 === Automatic, a, v0]]|>;
pxSpec2[n_, v0_, {a_?NumericQ, b_?NumericQ}] := <|"name" -> n, "min" -> N[a], "max" -> N[b], "step" -> N[(b - a)/60], "init" -> N[If[v0 === Automatic, a, v0]]|>;
pxSpec2[n_, v0_, {l_List}] := <|"name" -> n, "values" -> (pxNum /@ l), "init" -> pxNum[If[v0 === Automatic, First[l], v0]]|>;
pxSpec2[___] := $Failed;
SetAttributes[pxManipStart, HoldAll];
pxManipStart[Hold[b_], Hold[specs___], play_] := Module[{lst, ctr, names, str, fn, id, init},
  lst = List @@ Map[HoldComplete, Hold[specs]];
  ctr = pxSpec /@ lst;
  If[MemberQ[ctr, $Failed] || ctr === {}, Return[pxOut[b]]];
  names = #["name"] & /@ ctr;
  str = ToString[Unevaluated[b], InputForm];
  fn = ToExpression["Function[{" <> StringRiffle[names, ","] <> "}, " <> str <> "]"];
  id = ++pxManipId;
  pxManips[id] = fn;
  init = #["init"] & /@ ctr;
  pxEmitJSON["manip", <|"id" -> id, "controls" -> ctr, "play" -> play, "frame" -> pxResult[fn @@ init]|>]];
pxListStart[l_] := Module[{id, fn, lst = l},
  fn = Function[{i}, lst[[i]]];
  id = ++pxManipId; pxManips[id] = fn;
  pxEmitJSON["manip", <|"id" -> id, "controls" -> {<|"name" -> "i", "min" -> 1., "max" -> N[Length[l]], "step" -> 1., "init" -> 1.|>}, "play" -> True, "frame" -> pxResult[fn[1]]|>]];
pxFrame[a_Association] := Module[{id = a["id"], fn, vals = a["values"]},
  fn = pxManips[id];
  If[Head[fn] === Missing, Return[Null]];
  pxEmitJSON["frame", <|"id" -> id, "frame" -> pxResult[fn @@ vals]|>]];

SetAttributes[pxEval, HoldAll];
pxEval[Hold[Animate[b_, specs__]]] := pxManipStart[Hold[b], Hold[specs], True];
pxEval[Hold[Manipulate[b_, specs__]]] := pxManipStart[Hold[b], Hold[specs], False];
pxEval[Hold[ListAnimate[l_, ___]]] := pxListStart[l];
pxEval[Hold[e_]] := pxOut[e];
pxRun[code_String] := Module[{stream, exprs},
  stream = StringToStream[code];
  exprs = ReadList[stream, Hold[Expression]];
  Close[stream];
  Scan[pxEval, exprs]];
WriteString["stdout", "<<PXREADY>>\n"];
(* 図の最初の書き出しは、フロントエンドの起動などで、40 秒ほどかかる。先に小さな図を作って、温めておく (引数に nowarm があれば、しない) *)
If[Length[$ScriptCommandLine] < 2 || $ScriptCommandLine[[2]] =!= "nowarm",
  Quiet[
    UsingFrontEnd[1];
    ExportString[Graphics[Circle[]], {"Base64", "PNG"}];
    ExportString[Plot[x, {x, 0, 1}], {"Base64", "PNG"}];
    ExportString[Plot3D[x y, {x, 0, 1}, {y, 0, 1}], "X3D"]]];
While[True,
  line = InputString[""];
  If[line === EndOfFile, Break[]];
  If[StringStartsQ[line, "RUN:"],
    pxRun[ByteArrayToString[BaseDecode[StringDrop[line, 4]]]];
    WriteString["stdout", "<<PXEND>>\n"]];
  If[StringStartsQ[line, "FRAME:"],
    pxFrame[ImportString[ByteArrayToString[BaseDecode[StringDrop[line, 6]]], "RawJSON"]];
    WriteString["stdout", "<<PXEND>>\n"]];
  If[line === "QUIT", Break[]]
];