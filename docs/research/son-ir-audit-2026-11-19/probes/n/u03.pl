our $x = "a"; $x = $x . scalar($x =~ tr/a/z/); print "$x\n";
