our $x = "a"; eval { $x = $x . die("q\n") }; print "$x\n";
