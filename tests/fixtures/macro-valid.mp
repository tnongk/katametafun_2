% §2: 本体から型関係を推論するマクロの適格例
numeric n;
pair P;
vardef twice(expr x) = 2 * x enddef;
vardef mid(expr a, b) = (a + b) / 2 enddef;
n := twice(3);
P := mid((0, 0), (2, 4));
draw (0, 0) -- P -- (n, 0);
