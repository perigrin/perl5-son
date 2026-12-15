our $x = "a"; sub f { for (@_) { $_ = "z" } "b" } $x = $x . f($x); print "$x\n";
