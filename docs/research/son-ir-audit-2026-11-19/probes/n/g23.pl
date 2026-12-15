package Q; our $x = "a"; sub f { $x = "z"; "b" } package main; $Q::x = $Q::x . Q::f(); print "$Q::x\n";
