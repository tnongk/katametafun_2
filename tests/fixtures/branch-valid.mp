% §5: 分岐・反復・名前生成の適格例
boolean b;
b := true;
if b: draw fullcircle; else: draw unitsquare; fi;
numeric n;
n := if b: 1 else: 2 fi;
for i = 1 upto 3: draw (i, 0) -- (1, 1); endfor;
path P;
P := for i = 1 upto 3: (i, 0) -- endfor (0, 0);
draw P;
numeric xa;
forsuffixes v = xa: v := 5; endfor;
def setx(suffix s) = s := 7 enddef;
setx(xa);
def show(text t) = draw t enddef;
show(fullcircle);
def byone = step 1 until enddef;
for i = 1 byone 3: draw (i, 0) -- (1, 1); endfor;
let myup = upto;
for i = 1 myup 3: draw fullcircle; endfor;
vardef isdigit primary d = ("0" <= d) and (d <= "9") enddef;
boolean bb;
bb := isdigit "5";
begingroup
  numeric g;
  g := 1;
endgroup;
