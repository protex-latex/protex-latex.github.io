-- texlua 開発用\test_c.lua : C のサブセットのインタプリタのテスト
local function load_c()
  local f = assert(io.open("protex_c.lua", "rb")); local src = f:read("*a"); f:close()
  local chunk = assert(load(src, "protex_c.lua"))
  local P = {}
  local esc = function(s) return (s:gsub("[\\&%%$#_{}~^]", function(c) return "\\" .. c end)) end
  local warns = {}
  local run = chunk(P, esc, function(m) warns[#warns + 1] = m end)
  return run, P, warns
end
local run_c, P, warns = load_c()
local fails = 0
local function run(src, input)
  local lines = {}
  for ln in (src .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = ln end
  for k in pairs(warns) do warns[k] = nil end
  run_c(lines, { input = input, show = "out" })
  return P.c_last_output
end
local function check(name, src, want, input)
  local got = run(src, input)
  if got ~= want then
    fails = fails + 1
    print("NG  " .. name .. "\n    got : " .. got:gsub("\n", "\\n") .. "\n    want: " .. want:gsub("\n", "\\n") .. (#warns > 0 and ("\n    warn: " .. warns[1]) or ""))
  else print("OK  " .. name) end
end

check("hello", [[
#include <stdio.h>
int main(void) { printf("Hello, %s! %d\n", "world", 42); return 0; }]], "Hello, world! 42\n")

check("整数の割り算と剰余", [[
int main() { printf("%d %d %d %d %.2f\n", \frac{7}{2}, -\frac{7}{2}, 7%3, -7%3, \frac{7}{2.0}); return 0; }]], "3 -3 1 -1 3.50\n")

check("for と配列の和", [[
int main() {
  int a[5] = {1, 2, 3, 4, 5};
  int s = 0;
  for (int i = 0; i < 5; i++) s += a[i];
  printf("%d\n", s);
  return 0;
}]], "15\n")

check("再帰 (階乗・フィボナッチ)", [[
long fact(int n) { return n <= 1 ? 1 : n * fact(n - 1); }
int fib(int n) { if (n < 2) return n; return fib(n-1) + fib(n-2); }
int main() { printf("%ld %d\n", fact(15), fib(20)); }]], "1307674368000 6765\n")

check("素数", [[
int isprime(int n) {
  if (n < 2) return 0;
  for (int i = 2; i * i <= n; i++) if (n % i == 0) return 0;
  return 1;
}
int main() {
  int c = 0;
  for (int n = 1; n <= 50; n++) if (isprime(n)) { printf("%d ", n); c++; }
  printf("\ncount=%d\n", c);
}]], "2 3 5 7 11 13 17 19 23 29 31 37 41 43 47 \ncount=15\n")

check("ポインタと swap", [[
void swap(int *a, int *b) { int t = *a; *a = *b; *b = t; }
int main() {
  int x = 3, y = 5;
  swap(&x, &y);
  printf("%d %d\n", x, y);
  int arr[3] = {10, 20, 30};
  int *p = arr;
  p++;
  printf("%d %d %d\n", *p, p[1], *(p - 1));
}]], "5 3\n20 30 10\n")

check("2次元配列 (行列の積)", [[
int main() {
  int A[2][3] = {{1,2,3},{4,5,6}};
  int B[3][2] = {{7,8},{9,10},{11,12}};
  int C[2][2];
  for (int i = 0; i < 2; i++)
    for (int j = 0; j < 2; j++) {
      C[i][j] = 0;
      for (int k = 0; k < 3; k++) C[i][j] += A[i][k] * B[k][j];
    }
  for (int i = 0; i < 2; i++) printf("%d %d\n", C[i][0], C[i][1]);
}]], "58 64\n139 154\n")

check("文字列", [[
#include <string.h>
int main() {
  char s[20] = "hello";
  char t[20];
  strcpy(t, s);
  strcat(t, " world");
  printf("%s %d %d\n", t, (int)strlen(t), strcmp(s, "hello"));
  for (int i = 0; s[i]; i++) printf("%c", s[i] - 32);
  printf("\n");
}]], "hello world 11 0\nHELLO\n")

check("構造体", [[
struct Point { double x, y; };
typedef struct { int id; struct Point p; } Item;
double dist(struct Point a, struct Point b) { return sqrt((a.x-b.x)*(a.x-b.x) + (a.y-b.y)*(a.y-b.y)); }
int main() {
  struct Point a = {0, 0}, b = {3, 4};
  Item it; it.id = 7; it.p = b;
  printf("%.1f %d %.0f\n", dist(a, b), it.id, it.p.y);
  struct Point *q = &b;
  q->x = 6;
  printf("%.1f\n", b.x);
}]], "5.0 7 4\n6.0\n")

check("malloc と連結リスト", [[
struct Node { int v; struct Node *next; };
int main() {
  struct Node *head = NULL;
  for (int i = 1; i <= 4; i++) {
    struct Node *n = (struct Node *)malloc(sizeof(struct Node));
    n->v = i * i; n->next = head; head = n;
  }
  int s = 0;
  for (struct Node *p = head; p != NULL; p = p->next) { printf("%d ", p->v); s += p->v; }
  printf("| %d\n", s);
}]], "16 9 4 1 | 30\n")

check("動的配列", [[
int main() {
  int n = 5;
  int *a = (int *)malloc(n * sizeof(int));
  for (int i = 0; i < n; i++) a[i] = i * 2;
  int s = 0;
  for (int i = 0; i < n; i++) s += a[i];
  printf("%d\n", s);
  free(a);
}]], "20\n")

check("scanf", [[
int main() {
  int a, b; double x;
  scanf("%d %d %lf", &a, &b, &x);
  printf("%d %.2f\n", a + b, x * 2);
}]], "7 3.50\n", "3 4 1.75")

check("switch / while / do", [[
int main() {
  for (int i = 0; i < 4; i++) {
    switch (i) {
      case 0: printf("zero "); break;
      case 1: printf("one ");
      case 2: printf("two "); break;
      default: printf("other ");
    }
  }
  int n = 3; do { printf("%d", n); n--; } while (n > 0);
  printf("\n");
}]], "zero one two two other 321\n")

check("マクロ・定数・enum", [[
#define N 4
#define SQ(x) ((x)*(x))
enum Color { RED, GREEN = 5, BLUE };
int main() {
  int a[N];
  for (int i = 0; i < N; i++) a[i] = SQ(i + 1);
  printf("%d %d %d %d %d\n", a[0], a[3], RED, GREEN, BLUE);
}]], "1 16 0 5 6\n")

check("グローバルと static", [[
int counter = 100;
int next(void) { static int c = 0; c++; counter++; return c; }
int main() { next(); next(); printf("%d %d\n", next(), counter); }]], "3 103\n")

check("sizeof と配列の個数", [[
int main() {
  int a[7]; double d; char c; long l;
  printf("%d %d %d %d %d\n", (int)(\frac{sizeof(a)}{sizeof(a[0])}), (int)sizeof(d), (int)sizeof(c), (int)sizeof(l), (int)sizeof(int));
}]], "7 8 1 8 4\n")

check("整数のオーバーフロー・型変換", [[
int main() {
  int x = 2147483647; x = x + 1;
  unsigned int u = 0; u = u - 1;
  int t = 3.99; char c = 65 + 256;
  double d = \frac{5}{2}; float f = 0.1f;
  printf("%d %u %d %c %.1f %.8f\n", x, u, t, c, d, f);
}]], "-2147483648 4294967295 3 A 2.0 0.10000000\n")

check("関数ポインタと qsort", [[
int cmp(const void *a, const void *b) { return *(int *)a - *(int *)b; }
int sq(int x) { return x * x; }
int main() {
  int a[6] = {5, 2, 9, 1, 7, 3};
  qsort(a, 6, sizeof(int), cmp);
  for (int i = 0; i < 6; i++) printf("%d ", a[i]);
  int (*fp)(int) = sq;
  printf("| %d\n", fp(9));
}]], "1 2 3 5 7 9 | 81\n")

check("math と printf の書式", [[
int main() {
  printf("%5.2f|%-6d|%06.1f|%e|%x|%o|%5s|%c\n", 3.14159, 42, 2.5, 12345.678, 255, 8, "ab", 'Z');
  printf("%.4f %.4f %.4f\n", sqrt(2), pow(2, 0.5), M_PI);
  printf("%d %ld\n", (int)floor(-2.5), (long)pow(2, 40));
}]], " 3.14|42    |0002.5|1.234568e+04|ff|10|   ab|Z\n1.4142 1.4142 3.1416\n-3 1099511627776\n")

check("ゼロ割りエラー", [[
int main() { int a = 0; printf("start\n"); printf("%d\n", \frac{1}{a}); }]], "start\n")

check("exit", [[
int main() { printf("a\n"); exit(0); printf("b\n"); }]], "a\n")

check("文字の判定", [[
int main() {
  char *s = "Hi 5!";
  int up = 0, dg = 0, sp = 0;
  for (int i = 0; s[i] != '\0'; i++) { if (isupper(s[i])) up++; if (isdigit(s[i])) dg++; if (isspace(s[i])) sp++; }
  printf("%d %d %d\n", up, dg, sp);
}]], "1 1 1\n")

check("ポインタ配列 (文字列の配列)", [[
int main() {
  char *names[] = {"alpha", "beta", "gamma"};
  for (int i = 0; i < 3; i++) printf("%s:%d ", names[i], (int)strlen(names[i]));
  printf("\n");
}]], "alpha:5 beta:4 gamma:5 \n")

check("ビット演算", [[
int main() { printf("%d %d %d %d %d %d\n", 6 & 3, 6 | 3, 6 ^ 3, 1 << 4, -16 >> 2, ~5); }]], "2 7 5 16 -4 -6\n")

check("複合代入・++/--・三項", [[
int main() {
  int a = 5; a += 3; a *= 2; a -= 1; a = \frac{a}{3}; a %= 4;
  int b = a++ + ++a;
  printf("%d %d %d\n", a, b, a > 2 ? 100 : 200);
}]], "3 4 100\n")

check("コンパイルエラーの表示", [[
int main() { int x = ; }]], "")

check("/ も使える", [[
int main() { int a = 20; a /= 3; printf("%d %d %.1f\n", 7 / 2, a, 9.0 / 2); }]], "3 6 4.5\n")
check("\\dfrac も使える", [[
int main() { printf("%d %.1f\n", \dfrac{9}{2}, \dfrac{9.0}{2}); }]], "4 4.5\n")
check("TeX operators", [[
int main() { int a = 6; a \oplus= 3; int b = 7 \bmod 4; int c = 1 \ll 3; int d = (5 \wedge 3) + (5 \vee 3); printf("%d %d %d %d %d %d\n", a, b, c, d, 1 \land 0, \neg 0); }]], "5 3 8 8 0 1\n")
print(fails == 0 and "全部OK" or (fails .. " 件 NG"))
