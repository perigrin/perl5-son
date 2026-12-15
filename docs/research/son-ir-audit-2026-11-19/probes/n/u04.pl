our $x = "a"; $x = $x . (0 + ($x =~ tr/a/z/)); print "$x\n";
