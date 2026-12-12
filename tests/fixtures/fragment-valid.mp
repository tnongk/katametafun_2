% §3: 構文断片マクロの適格例
def redink = withcolor red enddef;
def big = scaled 30 enddef;
def seg = -- (10, 10) -- (20, 0) enddef;
def neg = - enddef;
pair P;
P := neg (5, 5);
draw fullcircle big redink;
draw P seg;
draw fullcircle dashed evenly withopacity 0.5;
draw (0, 0) .. controls (1, 2) and (3, 4) .. (10, 10);
