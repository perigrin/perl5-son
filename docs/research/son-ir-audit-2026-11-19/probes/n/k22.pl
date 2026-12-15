my $x = "a"; my $f = sub { $x = "z"; "b" }; $x = join("", $x, $f->()); print "$x\n";
