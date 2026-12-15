our $x = "a"; sub f { $x = "z"; "b" } my %h = (k => $x, j => f()); print "$h{k}\n";
