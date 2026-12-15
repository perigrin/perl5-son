our $x = "a"; $x = $x . ($x =~ tr/a/z/) . "c"; print "$x\n";
