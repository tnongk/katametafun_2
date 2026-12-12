% §4: Fragment(from, to) の合成例
def beginstroke = draw enddef;
def redink = withcolor red enddef;
def semi = ; enddef;
def up = {dir 90} enddef;
pair A;
A := (0, 0);
beginstroke fullcircle redink semi
draw A up -- (10, 10);
draw A{dir 45} -- (5, 5);
