our $x = "a"; sub f { $x =~ tr/a/z/; "b" } $x = $x . f(); print "$x\n";
