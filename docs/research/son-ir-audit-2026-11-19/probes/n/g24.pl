package Q; our $x = "a"; package main; sub f { $Q::x = "z"; "b" } { package Q; $x = $x . main::f(); } print "$Q::x\n";
