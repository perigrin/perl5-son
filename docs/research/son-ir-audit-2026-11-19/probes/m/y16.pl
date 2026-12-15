sub srt { package P; my @a = ("b", "a"); sub f { $a .= "." } my @s = sort { f(); $a cmp $b } @a; "[@a][@s]" } print srt(), "\n";
