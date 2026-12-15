our $x = "a"; sub f { $x = "z"; "b" } my %h = ($x => f()); print join(",", %h), "\n";
