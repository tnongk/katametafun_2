% §6: 精密型モード（--precise）での適格例
point A, B, C;
length L;
angle T;
A := (0, 0);
B := (2, 2);
C := A + (B - A) / 2;
L := 3mm + 4mm;
T := 45deg;
closedpath outline;
outline := A -- B -- cycle;
fill outline;
draw outline rotated T;
