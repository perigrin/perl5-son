our $x = "a"; $x = $x . ($x =~ tr/a/z/ ? "y" : "n"); print "$x\n";
