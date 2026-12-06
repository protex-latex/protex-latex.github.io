(* ProTeX / Mathematica 拡張のカーネル: 標準入力から  RUN:<base64 のコード>  の行を読み、結果を  <<PX:種類:base64>>  の行で返す *)
$Pre = Identity;
pxB[s_String] := BaseEncode[StringToByteArray[s]];
pxEmit[kind_String, s_String] := WriteString["stdout", "<<PX:" <> kind <> ":" <> pxB[s] <> ">>\n"];
pxGfxHeads = {Graphics, Graphics3D, Image, Image3D, Legended, GraphicsRow, GraphicsColumn, GraphicsGrid, Graph, Graph3D, Histogram, Histogram3D, GeoGraphics, Show};
pxIsGfx[e_] := MemberQ[pxGfxHeads, Head[e]] || (Head[e] === Manipulate);
pxFrames[frames_List] := pxEmit["gif", ExportString[frames, {"Base64", "GIF"}, "DisplayDurations" -> 0.08, "AnimationRepetitions" -> Infinity]];
pxOut[Null] := Null;
pxOut[e_] := Module[{tex},
  If[pxIsGfx[e],
    pxEmit["png", ExportString[e, {"Base64", "PNG"}]],
    pxEmit["text", ToString[e, InputForm]];
    tex = Quiet@Check[ToString[TeXForm[e]], $Failed];
    If[StringQ[tex], pxEmit["tex", tex]]
  ]];
SetAttributes[pxEval, HoldAll];
pxEval[Hold[Animate[b_, {t_, a_, c_}, ___]]] := pxFrames[Table[b, {t, a, c, (c - a)/40}]];
pxEval[Hold[Animate[b_, {t_, a_, c_, d_}, ___]]] := pxFrames[Table[b, {t, a, c, d}]];
pxEval[Hold[Manipulate[b_, {t_, a_, c_}, ___]]] := pxFrames[Table[b, {t, a, c, (c - a)/30}]];
pxEval[Hold[Manipulate[b_, {t_, a_, c_, d_}, ___]]] := pxFrames[Table[b, {t, a, c, d}]];
pxEval[Hold[Manipulate[b_, {{t_, t0_}, a_, c_}, ___]]] := pxFrames[Table[b, {t, a, c, (c - a)/30}]];
pxEval[Hold[ListAnimate[l_, ___]]] := pxFrames[l];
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
    ExportString[Plot3D[x y, {x, 0, 1}, {y, 0, 1}], {"Base64", "PNG"}]]];
While[True,
  line = InputString[""];
  If[line === EndOfFile, Break[]];
  If[StringStartsQ[line, "RUN:"],
    pxRun[ByteArrayToString[BaseDecode[StringDrop[line, 4]]]];
    WriteString["stdout", "<<PXEND>>\n"]];
  If[line === "QUIT", Break[]]
];