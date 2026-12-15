our $x = "a"; sub f { $x = "z"; "b" } my $r = [$x, f()]; print "@$r\n";
